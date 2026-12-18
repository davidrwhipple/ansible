#!/bin/bash
#
# 7-run.sh - PROCEDURE STEP 7 OF 7: the real run (snapshot, update, reboot,
# check). With --dry-run it is step 6, the practice run (6-dry-run.sh runs
# exactly that).
#
# Asks for the requester (first name, last name, email), shows what is about
# to happen and asks before starting. Servers are done one at a time; after
# every step the results are shown and you are asked whether to continue
# (yes), move on to the next server (skip) or stop (quit).
# Reports are written to <YYYY-MM-DD>-snap-patch-reboot-check/ under the
# folder you run this from - or, if that is this tool's own folder (or inside
# it), under ~/snap-patch-reboot-check-reports/. Reports hold names, email
# addresses and server details, so they are NEVER written inside the tool's
# folder (which gets copied between customers).
#
# Usage: 7-run.sh [options] [-- extra ansible-playbook options]
#   -i, --inventory FILE   servers to process
#                          (default: input/inventory.ini next to this script)
#   -r, --request FILE     optional defaults: requester, cc, ticket, reason
#                          (default: input/request.json in this folder,
#                          if present)
#       --first NAME       requester's first name  } asked for when not
#       --last NAME        requester's last name   } given (required with
#       --email ADDR       requester's email       } --yes, unless the
#                                                    request file has them)
#   -l, --limit NAMES      only these servers, e.g. -l web01.example.com,web02.example.com
#   -n, --dry-run          read-only: checks, update preview, snapshot space
#                          check; no snapshot, update or reboot
#   -y, --yes              no questions (for cron / unattended runs)
#   -K, --ask-become-pass  ask for the sudo password (always done in
#                          interactive runs; with --yes it needs a terminal,
#                          else use passwordless sudo)
#   -o, --reports DIR      where to put the <date>-snap-patch-reboot-check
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
readonly NAME_RE="^[[:alpha:]][[:alpha:] .'-]*$"
# Rules 78 characters wide: ==== and ----
printf -v LINE '%78s' ''
LINE="${LINE// /=}"
DASH="${LINE//=/-}"
readonly LINE DASH

# Settings from the command line (see parse_options).
inventory="${HERE}/input/inventory.ini"
request="${HERE}/input/request.json"
limit=""
dry_run=false
yes=false
ask_password=false
send_email=true
first=""
last=""
email=""
report_base=""
report_note=""
extra=()

# Worked out from the settings.
stamp=""          # this run: YYYYMMDD-HHMMSS
report_dir=""
hosts=()
ticket=""
reason=""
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
      --first)              need_value "$@"; first="$2"; shift ;;
      --last)               need_value "$@"; last="$2"; shift ;;
      --email)              need_value "$@"; email="$2"; shift ;;
      -o|--reports)         need_value "$@"; report_base="$2"; report_base_given=1; shift ;;
      -n|--dry-run)         dry_run=true ;;
      -y|--yes)             yes=true ;;
      -K|--ask-become-pass) ask_password=true ;;
      --no-email)           send_email=false ;;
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
# Asks for a value until it matches a pattern. The current value is already
# on the line, ready to edit (Backspace, Delete, arrows) or accept with Enter.
# Arguments:
#   Name of the variable to set, the question, the pattern, the error text.
#######################################
prompt() {
  local variable="$1"
  local question="$2"
  local pattern="$3"
  local error="$4"
  local current="${!1}"
  local answer
  while true; do
    read -e -r -p "$(printf '   %-11s: ' "${question}")" -i "${current}" \
      answer || die "no answer"
    answer="$(sed 's/^[[:space:]]*//; s/[[:space:]]*$//' <<<"${answer}")"
    if [[ "${answer}" =~ ${pattern} ]]; then
      printf -v "${variable}" '%s' "${answer}"
      return
    fi
    echo "     ${error}"
  done
}

#######################################
# A value from the request file, unless it is a CHANGE-ME placeholder.
# Arguments:
#   The jq path, e.g. .requester.email
# Outputs:
#   The value (or nothing) to STDOUT.
#######################################
from_request() {
  [[ -n "${request}" ]] || return 0
  jq -r "$1 // empty" "${request}" 2>/dev/null | grep -v 'CHANGE-ME'
}

#######################################
# Checks the files and tools, and that only one run is going at a time.
#######################################
check_setup() {
  [[ -f "${inventory}" ]] || die "inventory file not found: ${inventory}"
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
  flock -n 9 || die "another snap-patch-reboot-check run is already in progress:" \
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
  echo " FIRST, THIS MACHINE: the quick checks of steps 1-4 (1-requirements.sh --preflight)"
  echo "${LINE}"
  out="$("${HERE}/1-requirements.sh" --no-network --preflight 2>&1)"
  rc=$?
  # Show the result lines (OK / WARN / MISS) and the last line.
  grep -vE '^snap-patch-reboot-check - requirements on' <<<"${out}" | cat -s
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
# Step 5's checks on EVERY server in the inventory (SSH, sudo, system, VM,
# vCenter rights): a run starts only when all of them pass - also with -l,
# so the list is always right as a whole.
#######################################
check_servers() {
  echo
  echo "${LINE}"
  echo " THEN, EVERY SERVER: the checks of step 5 (5-check-servers.sh)"
  echo "${LINE}"
  if ! "${HERE}/5-check-servers.sh" --preflight -i "${inventory}"; then
    echo
    echo "The run did not start, and nothing was changed: every server in the"
    echo "list must pass these checks first (also with -l). No report is"
    echo "written: the lines above say which server, what is wrong and how to"
    echo "fix it. Fix them, then check again:"
    procedure_next 5 "" "then this step again"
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
    report_base="${HOME}/snap-patch-reboot-check-reports"
    report_note="(not inside the tool's folder)"
  else
    report_base="$(realpath "${PWD}")"
  fi
  report_dir="${report_base}/${stamp:0:4}-${stamp:4:2}-${stamp:6:2}"
  report_dir+="-snap-patch-reboot-check"
}

#######################################
# The servers in the inventory: the names listed on their own (Ansible calls
# them "ungrouped") or under [patch_targets]; only --limit ones, if given.
#######################################
find_servers() {
  local limit_option=()
  [[ -n "${limit}" ]] && limit_option=(--limit "${limit}")
  mapfile -t hosts < <(ansible "patch_targets:ungrouped" -i "${inventory}" \
                         "${limit_option[@]}" --list-hosts 2>/dev/null \
                       | sed -n '/^ *hosts (/d; s/^ \{2,\}//p')
  (( ${#hosts[@]} > 0 )) && return 0
  if [[ -z "${limit}" ]]; then
    die "no servers selected - list them in ${inventory}" \
        "(one name per line; see usage.txt)"
  fi
  echo "The names after -l must be written exactly as in ${inventory}," >&2
  echo "e.g. (the first ones there):" >&2
  grep -vE '^[[:space:]]*([#;[]|$)' "${inventory}" | awk '{print "    " $1}' | head -n 5 >&2
  die "no server in ${inventory} matches -l ${limit}"
}

#######################################
# Gets the requester: from the options, the request file, or by asking.
#######################################
get_requester() {
  [[ -n "${first}" ]] || first="$(from_request .requester.first_name)"
  [[ -n "${last}" ]] || last="$(from_request .requester.last_name)"
  [[ -n "${email}" ]] || email="$(from_request .requester.email)"
  if [[ "${yes}" == true ]]; then
    [[ "${first}" =~ ${NAME_RE} && "${last}" =~ ${NAME_RE} \
       && "${email}" =~ ${EMAIL_RE} ]] \
      || die "with --yes, give --first, --last and --email" \
             "(or a request file containing them)"
  else
    echo
    echo " Who is this run for?  (edit the line, then press Enter)"
    prompt first "First name" "${NAME_RE}" \
      "please enter a first name (letters, spaces, . ' -)"
    prompt last "Last name" "${NAME_RE}" \
      "please enter a last name (letters, spaces, . ' -)"
    prompt email "Email" "${EMAIL_RE}" \
      "that does not look like an email address"
  fi
  ticket="$(from_request .ticket)"
  reason="$(from_request .reason)"
}

#######################################
# Summary lines: " Label      : value", a continuation line, a step line.
#######################################
row() {
  printf ' %-11s: %s\n' "$1" "$2"
}
more() {
  printf ' %-11s  %s\n' "" "$1"
}
step() {
  printf ' %-11s  %s  %-30s %s\n' "" "$1" "$2" "$3"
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
  printf ' %-40s%37s\n' "SNAP / PATCH / REBOOT / CHECK" "${title_note}"
  echo "${LINE}"
  row "Requester" "${first} ${last} <${email}>"
  row "Ticket" "${ticket:-none}"
  row "Reason" "${reason:-none}"
  row "Inventory" "${inventory}"
  row "Servers" "${#hosts[@]} - ${hosts[0]}"
  for host in "${hosts[@]:1}"; do
    more "    ${host}"
  done
  row "Reports" "${report_dir}/"
  [[ -n "${report_note}" ]] && more "${report_note}"
  if [[ "${send_email}" == true ]]; then
    row "Email" "to the requester when finished"
  else
    row "Email" "off (--no-email)"
  fi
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
  row "Order" "one server at a time, each through run steps a to g"
  row "Run steps" ""
  step a "pre-flight checks" "read-only"
  more "    this machine: 1-requirements.sh (done above)"
  more "    every server: the checks of step 5 (done above)"
  more "    each server: SSH, sudo, supported OS, not this machine,"
  more "    services recorded, compared in run step g"
  step b "vCenter lookup" "read-only"
  more "    vCenter login: sees hosts, VMs, snapshots;"
  more "    may snapshot each VM"
  step c "space check + update preview" "read-only"
  step d "snapshot" "${snapshot_does}"
  step e "install the updates" "${update_does}"
  step f "reboot" "${update_does}"
  step g "post-reboot checks" "read-only"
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

  # This run's request: the request file (if any) with the requester as
  # entered.
  run_request="${report_dir}/request-${stamp}.json"
  [[ -n "${request}" ]] && base="$(cat "${request}")"
  jq -n --argjson base "${base}" \
        --arg f "${first}" --arg l "${last}" --arg e "${email}" \
        '$base + {requester: {first_name: $f, last_name: $l, email: $e}}' \
        > "${run_request}" \
    || die "could not write ${run_request}"

  export ANSIBLE_CONFIG="${HERE}/ansible/ansible.cfg"
  export ANSIBLE_LOG_PATH="${report_dir}/snap-patch-reboot-check-${stamp}.log"
  [[ "${yes}" == true ]] && asking=false
  settings="$(jq -nc --arg stamp "${stamp}" --arg folder "${report_dir}" \
    --arg request "${run_request}" --argjson dry "${dry_run}" \
    --argjson ask "${asking}" --argjson email "${send_email}" \
    --arg req_summary "${requirements_summary}" \
    --argjson req_ok "${requirements_ok}" \
    --args \
    '{patch_run_stamp: $stamp, patch_report_folder: $folder,
      patch_request_file: $request, patch_dry_run: $dry,
      patch_ask_at_checkpoints: $ask, patch_send_email: $email,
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
    "${HERE}/ansible/snap-patch-reboot-check.yml" 9>&-
}

#######################################
# The procedure banner: where this script is in the procedure.
#######################################
banner() {
  if [[ "${dry_run}" == true ]]; then
    procedure_banner 6 "practice run (6-dry-run.sh) - changes nothing"
  else
    procedure_banner 7 "the REAL run (7-run.sh): snapshot, update, reboot, check"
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
    procedure_next 6 "" "again, after fixing it"
  elif [[ "${dry_run}" == true ]]; then
    echo
    echo "Read the practice report. If it looks right:"
    procedure_next 7 "" "the real run, on the same servers"
  else
    echo
    echo "Done. Next time you patch: step 6 (practice), then step 7."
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
  get_requester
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
