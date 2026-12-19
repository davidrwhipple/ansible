#!/bin/bash
#
# 4d-patch-servers.sh - PROCEDURE STEP 4d: patch the servers (snapshot, update, reboot,
# validate). With --dry-run it is step 4c, practice patching (4c-practice-patching.sh runs
# exactly that).
#
# Shows what is about to happen (and where the report is emailed) and
# asks before starting. Servers are done one at a time; after
# every step the results are shown and you are asked whether to continue
# (yes), move on to the next server (skip) or stop (quit).
# Reports are written to <YYYY-MM-DD>-snap-patch-reboot-validate/ under the
# folder you run this from - or, if that is this tool's own folder (or inside
# it), under ~/snap-patch-reboot-validate-reports/. Reports hold names, email
# addresses and server details, so they are NEVER written inside the tool's
# folder (which gets copied between customers).
#
# Usage: 4d-patch-servers.sh [options] [-- extra ansible-playbook options]
#   -i, --inventory FILE   servers to process
#                          (default: input/inventory.ini next to this script)
#   -r, --request FILE     optional: ticket, cc
#                          (default: input/request.json in this folder,
#                          if present)
#       --email ADDR       email the report to ADDR (default: the address
#                          step 3 tested; none = no email, the report is
#                          still written)
#   -l, --limit NAMES      only these servers, e.g. -l web01.example.com,web02.example.com
#   -n, --dry-run          read-only: checks, update preview, snapshot space
#                          check; no snapshot, update or reboot
#   -y, --yes              no questions (for cron / unattended runs)
#   -K, --ask-become-pass  ask for the sudo password (always done in
#                          interactive runs; with --yes it needs a terminal,
#                          else use passwordless sudo)
#   -o, --reports DIR      where to put the <date>-snap-patch-reboot-validate
#                          folder (default: current folder; never inside
#                          this tool's folder)
#       --no-email         write the report but do not email it
#   -h, --help
#
# Full instructions: usage.txt (plain text) or docs/USAGE.md.
#
# Exit status: 0 = every server SUCCESS or WARNING (email is optional:
#              not sending it does not change this); non-zero otherwise
#              (see the report).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
# shellcheck source=lib/procedure.sh
. "${HERE}/lib/procedure.sh"
readonly EMAIL_RE='^[A-Za-z0-9._%+-]+@'\
'[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$'
# Rules 78 characters wide: ==== and ----
printf -v LINE '%78s' ''
LINE="${LINE// /=}"
DASH="${LINE//=/-}"
readonly LINE DASH

# Settings from the command line (see parse_options).
inventory="$(procedure_default_inventory)"   # -i FILE, else the setting
request="${HERE}/input/request.json"
limit=""
dry_run=false
yes=false
ask_password=false
no_email=false
email=""
report_base=""
report_note=""
extra=()

# Worked out from the settings.
stamp=""          # this run: YYYYMMDD-HHMMSS
report_dir=""
hosts=()
cc=()
email_row=""
ticket=""
requirements_summary=""   # last line of 1-requirements.sh (for the report)
requirements_warnings=()  # its [WARN] lines
requirements_ok=0         # number of [ OK ] lines

#######################################
# Prints an error to STDERR and exits 1.
# Arguments:
#   The message.
#######################################
die() {
  echo "ERROR: $*" >&2
  exit 1
}

#######################################
# Prints the help: the comment block at the top of this file.
#######################################
usage() {
  sed -n '2,/^set -uo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

#######################################
# Reads the command line into the settings above.
# Arguments:
#   The command line (see the file header).
#######################################
# An option like -l must have a value after it.
need_value() {
  if [[ $# -lt 2 || -z "$2" || "$2" == -* ]]; then
    echo "Option $1 needs a value after it (see the examples:   ./${0##*/} --help)" >&2
    exit 2
  fi
}

parse_options() {
  while (( $# > 0 )); do
    case "$1" in
      -i|--inventory)       need_value "$@"; inventory="$2"; inventory_given=1; shift ;;
      -r|--request)         need_value "$@"; request="$2"; request_given=1; shift ;;
      -l|--limit)           need_value "$@"; limit="$2"; shift ;;
      --email)              need_value "$@"; email="$2"; shift ;;
      -o|--reports)         need_value "$@"; report_base="$2"; report_base_given=1; shift ;;
      -n|--dry-run)         dry_run=true ;;
      -y|--yes)             yes=true ;;
      -K|--ask-become-pass) ask_password=true ;;
      --no-email)           no_email=true ;;
      -h|--help)            usage; exit 0 ;;
      --)                   shift; extra=("$@"); break ;;
      *)  echo "Unknown option: $1 - to see every option, type:   ./${0##*/} --help" >&2; exit 2 ;;
    esac
    shift
  done
  # The next step must use the same servers: procedure_next keeps these.
  [[ -n "${inventory_given:-}" ]] && printf -v PROCEDURE_KEEP_I -- '-i %q' "${inventory}"
  PROCEDURE_KEEP_RUN=""
  [[ -n "${limit}" ]] && printf -v PROCEDURE_KEEP_RUN -- '%s-l %q ' "${PROCEDURE_KEEP_RUN}" "${limit}"
  [[ -n "${request_given:-}" ]] && printf -v PROCEDURE_KEEP_RUN -- '%s-r %q ' "${PROCEDURE_KEEP_RUN}" "${request}"
  [[ -n "${report_base_given:-}" ]] && printf -v PROCEDURE_KEEP_RUN -- '%s-o %q ' "${PROCEDURE_KEEP_RUN}" "${report_base}"
  PROCEDURE_KEEP_RUN="${PROCEDURE_KEEP_RUN% }"
}

#######################################
# Asks a yes/no question until it gets y, yes, n or no (any case).
# Arguments:
#   The question.
# Returns:
#   0 for yes, 1 for no.
#######################################
yesno() {
  local answer
  while true; do
    read -e -r -p "$1 [y/n]: " answer || return 1
    answer="$(tr -d '[:space:]' <<<"${answer}")"
    case "${answer,,}" in
      y|yes) return 0 ;;
      n|no)  return 1 ;;
      *)     echo "   please answer y, yes, n or no" ;;
    esac
  done
}

#######################################
# Asks a yes/no question; always "yes" with --yes.
# Arguments:
#   The question.
# Returns:
#   0 for yes, 1 for no.
#######################################
ask() {
  [[ "${yes}" == true ]] && return 0
  yesno "$1"
}

#######################################
# A value from the request file, unless it is a CHANGE-ME placeholder.
# Arguments:
#   The jq path, e.g. .ticket
# Outputs:
#   The value (or nothing) to STDOUT.
#######################################
from_request() {
  procedure_request_value "${request}" "${1#.}"
}

#######################################
# Checks the files and tools, and that only one run is going at a time.
#######################################
check_setup() {
  if [[ ! -f "${inventory}" ]]; then
    procedure_inventory_missing "${inventory}"
    die "the run cannot start (no list of servers)"
  fi
  inventory="$(realpath -e "${inventory}")"
  if [[ -e "${request}" ]]; then
    request="$(realpath -e "${request}")"
    jq empty "${request}" 2>/dev/null || die "${request} is not valid JSON"
  else
    request=""
  fi
  command -v ansible-playbook >/dev/null \
    || die "ansible-playbook not found (run 1-requirements.sh)"
  command -v jq >/dev/null || die "jq not found (run 1-requirements.sh)"
  if [[ "${yes}" != true && ! -t 0 ]]; then
    die "no terminal to ask questions on - use --yes for unattended runs"
  fi

  # One run at a time: the lock is held (file descriptor 9) until we exit.
  exec 9>"${HERE}/.run.lock"
  flock -n 9 || die "another snap-patch-reboot-validate run is already in progress:" \
    "wait for it to finish, then type the same command again"
}

#######################################
# Checks this machine with 1-requirements.sh (quick: no network checks).
# If something is missing, explains what happens next and lets
# 1-requirements.sh --install show exactly what it would install and ask
# before installing anything. Declining stops the run; nothing is changed.
# Sets requirements_summary and requirements_warnings for the report.
#######################################
check_requirements() {
  local out
  local rc
  echo
  echo "${LINE}"
  echo " FIRST, THIS MACHINE: the quick checks of steps 1-4a (1-requirements.sh --preflight)"
  echo "${LINE}"
  out="$("${HERE}/1-requirements.sh" --no-network --preflight 2>&1)"
  rc=$?
  # Show the result lines (OK / WARN / MISS) and the last line.
  grep -vE '^snap-patch-reboot-validate - requirements on' <<<"${out}" | cat -s
  if (( rc != 0 )); then
    echo
    echo "Something this tool needs is missing on this machine (the [MISS] lines above)."
    if [[ "${yes}" == true ]]; then
      die "requirements missing - nothing is installed in an unattended" \
          "(--yes) run. Run ${HERE}/1-requirements.sh --install first."
    fi
    echo "Next: 1-requirements.sh --install checks again (including the network,"
    echo "which can take a minute or two), then lists exactly what it would"
    echo "install and how (packages with sudo dnf / apt-get, govc downloaded"
    echo "to ~/bin) and asks before installing anything."
    echo "Things it cannot install (such as the vCenter login) are listed with"
    echo "the command that fixes them."
    if ! ask " See what would be installed?"; then
      die "requirements missing - run stopped, nothing was installed or changed"
    fi
    "${HERE}/1-requirements.sh" --install --preflight \
      || die "requirements still missing - the run stopped before it started" \
             "(see the [MISS] lines above)"
    out="$("${HERE}/1-requirements.sh" --no-network --preflight 2>&1)"
  fi
  requirements_summary="$(tail -1 <<<"${out}")"
  requirements_ok="$(grep -cE '^\s+\[ OK \]' <<<"${out}")"
  mapfile -t requirements_warnings < <(grep -E '^\s+\[WARN\]' <<<"${out}" \
                                       | sed -E 's/^\s+\[WARN\]\s+//; s/\s{2,}/: /')
}

#######################################
# Step 4b's checks on EVERY server in the inventory (SSH, sudo, system, VM,
# vCenter rights): a run starts only when all of them pass - also with -l,
# so the list is always right as a whole.
#######################################
check_servers() {
  echo
  echo "${LINE}"
  echo " THEN, EVERY SERVER: the checks of step 4b (4b-check-servers.sh)"
  echo "${LINE}"
  if ! "${HERE}/4b-check-servers.sh" --preflight -i "${inventory}"; then
    echo
    echo "The run did not start, and nothing was changed: every server in the"
    echo "list must pass these checks first (also with -l). No report is"
    echo "written: the lines above say which server, what is wrong and how to"
    echo "fix it. Fix them, then check again:"
    procedure_next 4b "" "then this step again"
    exit 1
  fi
}

#######################################
# Picks the report folder. Reports never go inside this tool's folder: they
# contain personal and customer data, and the folder is copied between
# customers.
#######################################
choose_report_folder() {
  stamp="$(date +%Y%m%d-%H%M%S)"
  if [[ -n "${report_base}" ]]; then
    report_base="$(realpath -m "${report_base}")"
    if [[ "${report_base}/" == "${HERE}/"* ]]; then
      die "--reports must be outside ${HERE}" \
          "(reports contain personal/customer data)"
    fi
  elif [[ "$(realpath "${PWD}")/" == "${HERE}/"* ]]; then
    report_base="${HOME}/snap-patch-reboot-validate-reports"
    report_note="(not inside the tool's folder)"
  else
    report_base="$(realpath "${PWD}")"
  fi
  report_dir="${report_base}/${stamp:0:4}-${stamp:4:2}-${stamp:6:2}"
  report_dir+="-snap-patch-reboot-validate"
}

#######################################
# The servers in the inventory (every group, as in the other two tools); only
# --limit ones, if given.
#######################################
find_servers() {
  local limit_option=()
  [[ -n "${limit}" ]] && limit_option=(--limit "${limit}")
  mapfile -t hosts < <(ansible "all:!localhost" -i "${inventory}" \
                         "${limit_option[@]}" --list-hosts 2>/dev/null \
                       | sed -n '/^ *hosts (/d; s/^ \{2,\}//p')
  (( ${#hosts[@]} > 0 )) && return 0
  if [[ -z "${limit}" ]]; then
    local why
    why="$(procedure_inventory_error "${inventory}")"
    [[ -z "${why}" ]] || die "the list of servers could not be read: ${inventory}, ${why}" \
        "(a line is: name  ip=ADDRESS  # what it is for - only # starts a note)"
    die "no servers selected - list them in ${inventory}" \
        "(one name per line; see usage.txt)"
  fi
  echo "The names after -l must be written exactly as in ${inventory}," >&2
  echo "e.g. (the first ones there):" >&2
  grep -vE '^[[:space:]]*([#;[]|$)' "${inventory}" | awk '{print "    " $1}' | head -n 5 >&2
  die "no server in ${inventory} matches -l ${limit}"
}

#######################################
# The email address the report goes to (lib/procedure.sh: --email, else
# the address step 3 tested; none with --no-email or when snap_send_email
# is false), and the request file's ticket and cc. Nothing is asked.
#######################################
get_email() {
  # lib/procedure.sh: the same rule in all three tools.
  email_row="$(procedure_email_row "${email}" "${no_email}")"
  email="$(procedure_email_to "${email}" "${no_email}")"
  [[ -z "${email}" || "${email}" =~ ${EMAIL_RE} ]] \
    || die "'${email}' does not look like an email address"
  ticket="$(from_request .ticket)"
  mapfile -t cc < <(from_request .cc)
}

#######################################
# Summary lines: " Label      : value", a continuation line, a step line.
#######################################
row() {
  printf ' %-13s: %s\n' "$1" "$2"
}
more() {
  printf ' %-13s  %s\n' "" "$1"
}
step() {
  printf ' %-13s  %s  %-30s %s\n' "" "$1" "$2" "$3"
}

#######################################
# Shows what is about to happen.
#######################################
show_summary() {
  local host
  local title_note=""
  local snapshot_does="CHANGES"
  local update_does="CHANGES"
  if [[ "${dry_run}" == true ]]; then
    title_note="(DRY RUN - read-only)"
    snapshot_does="room check only"
    update_does="skipped (dry run)"
  fi

  echo
  echo "${LINE}"
  printf ' %-40s%37s\n' "SNAP / PATCH / REBOOT / VALIDATE" "${title_note}"
  echo "${LINE}"
  row "Ticket" "${ticket:-none}"
  row "Inventory" "${inventory}"
  row "Servers" "${#hosts[@]} - ${hosts[0]}"
  for host in "${hosts[@]:1}"; do
    more "    ${host}"
  done
  row "Reports" "${report_dir}/"
  [[ -n "${report_note}" ]] && more "${report_note}"
  row "Email" "${email_row}"
  (( ${#cc[@]} > 0 )) && more "cc: ${cc[*]}"
  if [[ "${yes}" == true ]]; then
    row "Prompts" "none (--yes)"
  else
    row "Prompts" "after every step"
  fi
  if [[ "${yes}" == true && "${ask_password}" != true ]]; then
    row "sudo" "no password prompt (--yes): sudo must not need one"
  else
    row "sudo" "asked for once you confirm (Enter if none is needed)"
  fi
  echo "${DASH}"
  row "Order" "one server at a time, each through parts 1 to 7"
  row "Parts" ""
  step 1 "pre-flight checks" "read-only"
  more "    this machine: 1-requirements.sh (done above)"
  more "    every server: the checks of step 4b (done above)"
  more "    each server: SSH, sudo, supported OS, not this machine,"
  more "    services recorded, compared in part 7"
  step 2 "vCenter lookup" "read-only"
  more "    vCenter login: sees hosts, VMs, snapshots;"
  more "    may snapshot each VM"
  step 3 "space check + update preview" "read-only"
  step 4 "snapshot" "${snapshot_does}"
  step 5 "install the updates" "${update_does}"
  step 6 "reboot" "${update_does}"
  step 7 "post-reboot checks" "read-only"
  row "Checkpoint" "after each step you answer:"
  more "  yes  = continue with this server"
  more "  skip = stop this server, go on to the next"
  more "  quit = stop the whole run"
  echo "${LINE}"
  echo
}

#######################################
# Writes this run's request file and runs the playbook.
# Returns:
#   The playbook's exit status.
#######################################
run_playbook() {
  local run_request
  local base='{}'
  local asking=true
  local settings
  local arguments
  mkdir -p "${report_dir}" || die "cannot create ${report_dir}"

  # This run's request (kept with the reports): the request file, if any.
  run_request="${report_dir}/request-${stamp}.json"
  [[ -n "${request}" ]] && base="$(cat "${request}")"
  jq -n --argjson base "${base}" '$base' > "${run_request}" \
    || die "could not write ${run_request}"

  export ANSIBLE_CONFIG="${HERE}/ansible/ansible.cfg"
  export ANSIBLE_LOG_PATH="${report_dir}/snap-patch-reboot-validate-${stamp}.log"
  [[ "${yes}" == true ]] && asking=false
  settings="$(jq -nc --arg stamp "${stamp}" --arg folder "${report_dir}" \
    --arg request "${run_request}" --argjson dry "${dry_run}" \
    --argjson ask "${asking}" --argjson email "$([[ -n "${email}" ]] && echo true || echo false)" \
    --arg to "${email}" \
    --arg req_summary "${requirements_summary}" \
    --argjson req_ok "${requirements_ok}" \
    --args \
    '{patch_run_stamp: $stamp, patch_report_folder: $folder,
      snap_request_file: $request, snap_dry_run: $dry,
      snap_ask_at_checkpoints: $ask, snap_send_email: $email,
      snap_email_to: $to,
      patch_requirements: {summary: $req_summary, ok: $req_ok,
                           warnings: $ARGS.positional}}' \
    "${requirements_warnings[@]}")"
  arguments=(-i "${inventory}" -e "${settings}")
  # The setup and report steps run on this machine ("localhost"), so it must
  # always stay in the limit, or only the chosen servers would run and the
  # run would fail at once.
  [[ -n "${limit}" ]] && arguments+=(--limit "${limit},localhost")
  if [[ "${yes}" != true || "${ask_password}" == true ]]; then
    arguments+=(--ask-become-pass)
  fi

  # 9>&- : child processes (e.g. SSH connection helpers that linger) must
  # not hold the lock.
  ansible-playbook "${arguments[@]}" "${extra[@]}" \
    "${HERE}/ansible/snap-patch-reboot-validate.yml" 9>&-
}

#######################################
# The procedure banner: where this script is in the procedure.
#######################################
banner() {
  if [[ "${dry_run}" == true ]]; then
    procedure_banner 4c "practice patching (4c-practice-patching.sh) - changes nothing"
  else
    procedure_banner 4d "patch the servers - REAL (4d-patch-servers.sh): snapshot, update, reboot, check"
  fi
}

#######################################
# The NEXT line, from how the run ended.
# Arguments:
#   The playbook's exit status.
#######################################
next_step() {
  if (( $1 != 0 )); then
    echo
    echo "Something went wrong: read the report, and usage.txt, \"WHEN SOMETHING GOES WRONG\"."
    procedure_next 4c "" "again, after fixing it"
  elif [[ "${dry_run}" == true ]]; then
    echo
    echo "Read the practice report. If it looks right:"
    procedure_next 4d "" "patch them for real, the same servers"
  else
    echo
    echo "Done. Next time you patch: step 4c (practice), then step 4d."
  fi
}

#######################################
# Runs the playbook, then exits with its result: the number the playbook
# writes in RUN_RESULT_FILE (0 = all fine, 2 = see the report), or
# ansible-playbook's own exit status if it stopped before writing it.
#######################################
run_and_result() {
  local rc
  local result_file="${report_dir}/.result-${stamp}"
  rm -f "${result_file}"
  RUN_RESULT_FILE="${result_file}" "$@"
  rc=$?
  if [[ -s "${result_file}" ]]; then
    (( rc == 0 )) && rc="$(tr -dc '0-9' <"${result_file}")"
    rm -f "${result_file}"
  fi
  return "${rc:-1}"
}

#######################################
# The whole run: check, ask, run, report where the results are.
# Arguments:
#   The command line (see the file header).
#######################################
main() {
  local rc
  parse_options "$@"
  banner
  check_setup
  check_requirements
  find_servers
  check_servers
  choose_report_folder
  get_email
  show_summary
  if ! ask " Start the run?"; then
    echo "Nothing done."
    exit 0
  fi
  run_and_result run_playbook
  rc=$?
  echo
  echo "Reports and log: ${report_dir}/"
  next_step "${rc}"
  exit "${rc}"
}

main "$@"
