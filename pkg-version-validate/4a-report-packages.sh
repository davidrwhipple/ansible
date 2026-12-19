#!/bin/bash
#
# 4a-report-packages.sh - PROCEDURE STEP 4a: the package report.
#
# Which version of a package is on each server, and the
# newest version its own repositories offer. Changes nothing on the servers.
#
# A word such as  java  finds every INSTALLED package with java in its name
# (any case): java-17-openjdk, java-17-openjdk-headless, tzdata-java ...
# With --exact, only the package with exactly that name.
#
# Logs in to every server in input/inventory.ini (with Ansible, over SSH),
# looks the packages up, and writes a report: text, web page (HTML) and PDF;
# it can email it too. Reports are written to <YYYY-MM-DD>-pkg-version-validate/ under
# the folder you run this from - or, if that is this tool's own folder (or
# inside it), under ~/pkg-version-validate-reports/.
#
# Usage: 4a-report-packages.sh [options] WORD [WORD...] [-- extra ansible-playbook options]
#   WORD                   a word in the package names, e.g. java; several:
#                          java jdk python php  (or java,jdk,python,php);
#                          asked for when not given
#       --exact            only packages with exactly these names
#   -i, --inventory FILE   servers to check
#                          (default: input/inventory.ini next to this script)
#   -l, --limit NAMES      only these servers, e.g. -l web01.example.com,web02.example.com
#   -o, --reports DIR      where to put the <date>-pkg-version-validate folder
#                          (default: current folder; never inside this
#                          tool's folder)
#   -r, --request FILE     optional: ticket, cc
#                          (default: input/request.json in this folder,
#                          if present)
#       --email ADDR       email the report (PDF, HTML, text) to ADDR
#                          (default: the address step 3 tested; none = no
#                          email, the report is still written)
#       --no-email         write the report but do not email it
#       --no-refresh       do not refresh the package lists first (no sudo
#                          needed; "latest" may be a day or two old)
#   -y, --yes              no questions (for cron / unattended runs)
#   -K, --ask-become-pass  ask for the sudo password (always done in
#                          interactive runs that refresh; with --yes it needs
#                          a terminal, else use passwordless sudo)
#       --check            only check this machine (the same as
#                          ./1-requirements.sh)
#   -h, --help
#
# Examples:
#   ./4a-report-packages.sh java
#   ./4a-report-packages.sh java jdk python php
#   ./4a-report-packages.sh java,jdk,python,php --email me@example.com
#   ./4a-report-packages.sh --exact openssl openssh-server -l web01
#
# Full instructions: usage.txt
#
# Exit status: 0 = every server answered; non-zero otherwise (see the report).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
# shellcheck source=lib/procedure.sh
. "${HERE}/lib/procedure.sh"   # also makes input/inventory.ini the first time
DEFAULT_INVENTORY="$(procedure_default_inventory)"   # the setting, else input/
readonly DEFAULT_INVENTORY
readonly PKG_RE='^[A-Za-z0-9][A-Za-z0-9._+:~-]*$'
readonly EMAIL_RE='^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$'
printf -v LINE '%78s' ''
LINE="${LINE// /=}"
readonly LINE

# Settings from the command line (see parse_options).
inventory="${DEFAULT_INVENTORY}"
limit=""
yes=false
ask_password=false
refresh=true
match=contains
email=""          # --email; "" = the address step 3 tested
no_email=false
request=""        # -r FILE; "" = input/request.json, if present
ticket=""
cc=()
report_base=""
packages=()
extra=()

# Worked out from the settings.
report_note=""
stamp=""
report_dir=""
hosts=()

#######################################
# Prints an error to STDERR and exits 1.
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
# Adds words to the list: "java,jdk" and "java jdk" both give java and jdk;
# a word given twice is kept once.
# Arguments:
#   The words.
#######################################
split_words() {
  local w
  local have
  local parts=()
  read -r -a parts <<<"${*//,/ }"
  for w in "${parts[@]}"; do
    for have in "${packages[@]}"; do
      [[ "${have}" == "${w}" ]] && continue 2
    done
    packages+=("${w}")
  done
}

#######################################
# Reads the command line into the settings above.
#######################################
# An option like -l must have a value after it.
need_value() {
  if [[ $# -lt 2 || -z "$2" || "$2" == -* ]]; then
    echo "Option $1 needs a value after it, e.g.:   ./4a-report-packages.sh $1 ${NEED_EXAMPLE[$1]:-VALUE}" >&2
    echo "To see every option, type:   ./4a-report-packages.sh --help" >&2
    exit 2
  fi
}
declare -A NEED_EXAMPLE=([-l]="web01.example.com" [--limit]="web01.example.com" [-i]="input/other.ini"
                         [--inventory]="input/other.ini" [-o]="~/reports" [--reports]="~/reports"
                         [--email]="you@example.com"
                         [-r]="input/request.json" [--request]="input/request.json")

parse_options() {
  while (( $# > 0 )); do
    case "$1" in
      -i|--inventory)       need_value "$@"; inventory="$2"; shift ;;
      -l|--limit)           need_value "$@"; limit="$2"; shift ;;
      -o|--reports)         need_value "$@"; report_base="$2"; shift ;;
      --exact)              match=exact ;;
      -r|--request)         need_value "$@"; request="$2"; shift ;;
      --email)              need_value "$@"; email="$2"; shift ;;
      --no-email)           no_email=true ;;
      --no-refresh)         refresh=false ;;
      -y|--yes)             yes=true ;;
      -K|--ask-become-pass) ask_password=true ;;
      --check)              exec "${HERE}/1-requirements.sh" ;;
      -h|--help)            usage; exit 0 ;;
      --)                   shift; extra=("$@"); break ;;
      -*)  echo "Unknown option: $1 - to see every option, type:   ./4a-report-packages.sh --help" >&2; exit 2 ;;
      *)                    split_words "$1" ;;
    esac
    shift
  done
}

#######################################
# The address the report goes to (lib/procedure.sh: --email, else the one
# step 3 tested; none with --no-email or when the send_email setting is
# false).
#######################################
email_to() {
  procedure_email_to "${email}" "${no_email}"
}

#######################################
# The request file's details (input/request.json, or -r FILE): ticket
# and cc. Checks the cc addresses.
#######################################
read_request() {
  local address
  [[ -z "${request}" && -e "${HERE}/input/request.json" ]] && request="${HERE}/input/request.json"
  [[ -n "${request}" ]] || return 0
  [[ -r "${request}" ]] || die "request file not found: ${request}"
  python3 -c 'import json, sys; json.load(open(sys.argv[1]))' "${request}" 2>/dev/null \
    || die "${request} is not valid JSON (see input/request.example.json)"
  ticket="$(procedure_request_value "${request}" ticket)"
  mapfile -t cc < <(procedure_request_value "${request}" cc)
  for address in "${cc[@]}"; do
    [[ "${address}" =~ ${EMAIL_RE} ]] \
      || die "in ${request}: cc '${address}' does not look like an email address"
  done
}

#######################################
# Checks this machine with 1-requirements.sh (quick: no network checks),
# as every run does. If something is missing, offers to let
# 1-requirements.sh --install show exactly what it would install and ask
# before installing anything. Declining stops the run; nothing is changed.
#######################################
check_requirements() {
  local out
  echo
  echo "${LINE}"
  echo " FIRST, THIS MACHINE: the quick checks of steps 1-3 (1-requirements.sh --preflight)"
  echo "${LINE}"
  if out="$("${HERE}/1-requirements.sh" --no-network --preflight 2>&1)"; then
    grep -vE "^${PROCEDURE_TOOL} - requirements on" <<<"${out}" | cat -s
    return 0
  fi
  grep -vE "^${PROCEDURE_TOOL} - requirements on" <<<"${out}" | cat -s
  echo
  echo "Something this tool needs is missing on this machine (the [MISS] lines above)."
  if [[ "${yes}" == true ]]; then
    die "requirements missing - nothing is installed in an unattended" \
        "(--yes) run. Run ${HERE}/1-requirements.sh --install first."
  fi
  echo "Next: 1-requirements.sh --install checks again (including the network,"
  echo "which can take a minute or two), then lists exactly what it would"
  echo "install and how (packages with sudo dnf / apt-get) and asks before"
  echo "installing anything."
  procedure_yesno " See what would be installed?" \
    || die "requirements missing - run stopped, nothing was installed or changed"
  "${HERE}/1-requirements.sh" --install --preflight \
    || die "requirements still missing - the run stopped before it started" \
           "(see the [MISS] lines above)"
}

#######################################
# Checks what this run needs besides this machine: servers listed, and,
# when the report is emailed, an email address and a mail program.
#######################################
check_setup() {
  local missing=0
  local to
  local t
  miss() { printf '  [MISS]  %-29s %s\n' "$1" "$2" >&2; missing=1; }
  local no_servers=false
  if [[ -f "${inventory}" ]]; then
    inventory="$(realpath -e "${inventory}")"
    t="$(grep -cvE '^[[:space:]]*(#|;|\[|$)' "${inventory}")"
    if (( t == 0 )); then
      miss "inventory" "no servers listed yet in ${inventory}"
      no_servers=true
    fi
  else
    miss "inventory" "file not found: ${inventory}"
    procedure_inventory_missing "${inventory}"
  fi
  to="$(email_to)"
  if [[ -n "${to}" ]]; then
    [[ "${to}" =~ ${EMAIL_RE} ]] \
      || miss "email to" "'${to}' does not look like an email address"
    t="$(procedure_setting pkg_sendmail_program /usr/sbin/sendmail)"
    [[ -x "${t}" ]] \
      || miss "sendmail" "${t} not found: no email can be sent (use --no-email)"
  fi
  if (( missing )); then
    if [[ "${no_servers}" == true ]]; then
      echo >&2
      procedure_next 2 >&2
      echo "    (it opens the list of servers for you, then tests SSH to each)" >&2
    fi
    die "the run cannot start (the [MISS] lines above)"
  fi
  if [[ "${yes}" != true && ! -t 0 ]]; then
    die "no terminal to ask questions on - use --yes for unattended runs"
  fi
  return 0
}

#######################################
# Asks for the word(s) when none were given on the command line.
#######################################
get_packages() {
  local answer
  local p
  if (( ${#packages[@]} == 0 )); then
    [[ "${yes}" == true ]] && die "give a word to look for, e.g. ./4a-report-packages.sh -y java"
    echo
    echo " Which package?  (a word in its name, e.g. java; several: separate them with spaces)"
    while (( ${#packages[@]} == 0 )); do
      read -e -r -p "   Package    : " answer || die "no answer"
      split_words "${answer}"
    done
  fi
  for p in "${packages[@]}"; do
    [[ "${p}" =~ ${PKG_RE} ]] \
      || die "'${p}' is not a package name (letters, digits and . _ + : ~ -)"
  done
}

#######################################
# Picks the report folder. Reports never go inside this tool's folder: they
# hold the client's server details, and the folder is copied between clients.
#######################################
choose_report_folder() {
  stamp="$(date +%Y%m%d-%H%M%S)"
  if [[ -n "${report_base}" ]]; then
    report_base="$(realpath -m "${report_base}")"
    [[ "${report_base}/" == "${HERE}/"* ]] \
      && die "--reports must be outside ${HERE}"
  elif [[ "$(realpath "${PWD}")/" == "${HERE}/"* ]]; then
    report_base="${HOME}/pkg-version-validate-reports"
    report_note="(not inside the tool's folder)"
  else
    report_base="$(realpath "${PWD}")"
  fi
  report_dir="${report_base}/${stamp:0:4}-${stamp:4:2}-${stamp:6:2}-pkg-version-validate"
}

#######################################
# Every server in the inventory (any group), or only the --limit ones.
#######################################
find_servers() {
  local limit_option=()
  [[ -n "${limit}" ]] && limit_option=(--limit "${limit}")
  mapfile -t hosts < <(ANSIBLE_CONFIG="${HERE}/ansible/ansible.cfg" \
                         ansible 'all:!localhost' -i "${inventory}" \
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

# Summary lines: " Label        : value", and a continuation line.
row()  { printf ' %-13s: %s\n' "$1" "$2"; }
more() { printf ' %-13s  %s\n' "" "$1"; }

#######################################
# Shows what is about to happen.
#######################################
show_summary() {
  local host
  local to
  to="$(email_to)"
  echo
  echo "${LINE}"
  printf ' %-40s%37s\n' "PACKAGE VERSION CHECK" "(read-only)"
  echo "${LINE}"
  row "Ticket" "${ticket:-none}"
  if [[ "${match}" == exact ]]; then
    row "Search" "exact name: ${packages[*]}"
  else
    row "Search" "name contains: ${packages[*]} (any case)"
  fi
  row "Inventory" "${inventory}"
  row "Servers" "${#hosts[@]} - ${hosts[0]}"
  for host in "${hosts[@]:1}"; do
    more "    ${host}"
  done
  if [[ "${refresh}" == true ]]; then
    row "Package lists" "refreshed on each server first (sudo)"
  else
    row "Package lists" "as cached on each server (--no-refresh)"
  fi
  if [[ "${refresh}" != true ]]; then
    row "sudo" "not needed"
  elif [[ "${yes}" == true && "${ask_password}" != true ]]; then
    row "sudo" "no password prompt (--yes): sudo must not need one"
  else
    row "sudo" "password asked for next (just press Enter if none is needed)"
  fi
  row "Reports" "${report_dir}/"
  [[ -n "${report_note}" ]] && more "${report_note}"
  row "Email" "$(procedure_email_row "${email}" "${no_email}")"
  (( ${#cc[@]} > 0 )) && more "cc: ${cc[*]}"
  echo "${LINE}"
}

#######################################
# Runs the playbook.
# Returns:
#   The playbook's exit status.
#######################################
run_playbook() {
  local settings
  local arguments
  mkdir -p "${report_dir}" || die "cannot create ${report_dir}"
  export ANSIBLE_CONFIG="${HERE}/ansible/ansible.cfg"
  export ANSIBLE_LOG_PATH="${report_dir}/pkg-version-validate-${stamp}.log"
  settings="$(python3 -c '
import json, sys
print(json.dumps({"pkg_packages": sys.argv[6].split(),
                  "pkg_run_stamp": sys.argv[1], "pkg_report_folder": sys.argv[2],
                  "pkg_refresh_metadata": sys.argv[3] == "true", "pkg_match": sys.argv[4],
                  "pkg_email_to": sys.argv[5],
                  "pkg_request": {"ticket": sys.argv[7],
                                  "cc": sys.argv[8].split()}}))' \
    "${stamp}" "${report_dir}" "${refresh}" "${match}" "$(email_to)" \
    "${packages[*]}" "${ticket}" "${cc[*]}")" \
    || die "could not start (python3)"
  arguments=(-i "${inventory}" -e "${settings}")
  # The report is written on this machine ("localhost"): keep it in the limit.
  [[ -n "${limit}" ]] && arguments+=(--limit "${limit},localhost")
  if [[ "${refresh}" == true && ( "${yes}" != true || "${ask_password}" == true ) ]]; then
    arguments+=(--ask-become-pass)
  fi
  ansible-playbook "${arguments[@]}" "${extra[@]}" "${HERE}/ansible/pkg-version-validate.yml"
}

#######################################
# One run at a time (a second run started meanwhile stops at once).
#######################################
take_lock() {
  # One run at a time: the lock is held (file descriptor 9) until we exit.
  exec 9>"${HERE}/.run.lock"
  flock -n 9 || die "another ${PROCEDURE_TOOL} run is already in progress:" \
    "wait for it to finish, then type ./4a-report-packages.sh again"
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

main() {
  local rc
  local report
  parse_options "$@"
  # -y (no questions) with no word: say so now, before the checks.
  (( ${#packages[@]} > 0 )) || [[ "${yes}" != true ]] \
    || die "give a word to look for, e.g. ./4a-report-packages.sh -y java"
  read_request
  procedure_banner 4a "the package report (4a-report-packages.sh)"
  take_lock
  check_requirements
  check_setup
  get_packages
  choose_report_folder
  find_servers
  show_summary
  run_and_result run_playbook
  rc=$?
  echo
  echo "Reports and log: ${report_dir}/"
  if (( rc != 0 )); then
    echo "Some servers could not be checked: see the report (UNREACHABLE / FAILED),"
    echo "and usage.txt, \"WHEN SOMETHING GOES WRONG\"."
  fi
  echo
  report="$(ls "${report_dir}"/pkg-version-validate-*-"${stamp}".txt 2>/dev/null | head -n 1)"
  if [[ -n "${report}" ]]; then
    echo "NEXT, to read the report, type:   less -S ${report}"
    echo "    (press q to leave less; the .html and .pdf are next to it)"
  else
    echo "No report was written: see the messages above, and the log in"
    echo "${report_dir}/. usage.txt, \"WHEN SOMETHING GOES WRONG\", can help."
  fi
  exit "${rc}"
}

main "$@"
