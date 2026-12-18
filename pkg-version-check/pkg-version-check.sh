#!/bin/bash
#
# pkg-version-check.sh - which version of a package is on each server, and the
# newest version its own repositories offer. Changes nothing on the servers.
#
# A word such as  java  finds every INSTALLED package with java in its name
# (any case): java-17-openjdk, java-17-openjdk-headless, tzdata-java ...
# With --exact, only the package with exactly that name.
#
# Logs in to every server in input/inventory.ini (with Ansible, over SSH),
# looks the packages up, and writes a report: text, web page (HTML) and PDF;
# it can email it too. Reports are written to <YYYY-MM-DD>-pkg-version-check/ under
# the folder you run this from - or, if that is this tool's own folder (or
# inside it), under ~/pkg-version-check-reports/.
#
# Usage: pkg-version-check.sh [options] WORD [WORD...] [-- extra ansible-playbook options]
#   WORD                   a word in the package names, e.g. java; several:
#                          java jdk python php  (or java,jdk,python,php);
#                          asked for when not given
#       --exact            only packages with exactly these names
#   -i, --inventory FILE   servers to check
#                          (default: input/inventory.ini next to this script)
#   -l, --limit NAMES      only these servers, e.g. -l web01,web02
#   -o, --reports DIR      where to put the <date>-pkg-version-check folder
#                          (default: current folder; never inside this
#                          tool's folder)
#       --email ADDR       email the report (PDF, HTML, text) to ADDR
#                          (default: pkg_email_to in settings/settings.yml)
#       --no-email         do not email it, whatever the settings say
#       --no-refresh       do not refresh the package lists first (no sudo
#                          needed; "latest" may be a day or two old)
#   -y, --yes              no questions (for cron / unattended runs)
#   -K, --ask-become-pass  ask for the sudo password (always done in
#                          interactive runs that refresh; with --yes it needs
#                          a terminal, else use passwordless sudo)
#       --check            only check this machine has what the tool needs
#   -h, --help
#
# Examples:
#   ./pkg-version-check.sh java
#   ./pkg-version-check.sh java jdk python php
#   ./pkg-version-check.sh java,jdk,python,php --email me@example.com
#   ./pkg-version-check.sh --exact openssl openssh-server -l web01
#
# Full instructions: usage.txt
#
# Exit status: 0 = every server answered; non-zero otherwise (see the report).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
readonly SETTINGS="${HERE}/settings/settings.yml"
readonly DEFAULT_INVENTORY="${HERE}/input/inventory.ini"
readonly EXAMPLE_INVENTORY="${HERE}/input/inventory.example.ini"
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
email=""          # --email; "" = as settings.yml says
no_email=false
check_only=false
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
parse_options() {
  while (( $# > 0 )); do
    case "$1" in
      -i|--inventory)       inventory="$2"; shift ;;
      -l|--limit)           limit="$2"; shift ;;
      -o|--reports)         report_base="$2"; shift ;;
      --exact)              match=exact ;;
      --email)              email="$2"; shift ;;
      --no-email)           no_email=true ;;
      --no-refresh)         refresh=false ;;
      -y|--yes)             yes=true ;;
      -K|--ask-become-pass) ask_password=true ;;
      --check)              check_only=true ;;
      -h|--help)            usage; exit 0 ;;
      --)                   shift; extra=("$@"); break ;;
      -*)  echo "Unknown option: $1 (see --help)" >&2; exit 2 ;;
      *)                    split_words "$1" ;;
    esac
    shift
  done
}

#######################################
# One setting's value as written in settings/settings.yml (simple values
# only: a word or a "quoted string").
# Arguments:
#   The setting's name.
#######################################
setting() {
  sed -n "s/^$1:[[:space:]]*\"\{0,1\}\([^\"#]*\)\"\{0,1\}[[:space:]]*\(#.*\)\{0,1\}$/\1/p" \
    "${SETTINGS}" | head -1 | sed 's/[[:space:]]*$//'
}

#######################################
# The address the report goes to: --email, else the setting; none with
# --no-email.
#######################################
email_to() {
  [[ "${no_email}" == true ]] && return 0
  if [[ -n "${email}" ]]; then
    printf '%s' "${email}"
  else
    setting pkg_email_to
  fi
}

#######################################
# The first time: makes your own input/inventory.ini from the example (git
# ignores it, so your servers never go into the repository).
#######################################
make_inventory() {
  [[ "${inventory}" == "${DEFAULT_INVENTORY}" && ! -e "${DEFAULT_INVENTORY}" ]] || return 0
  [[ -f "${EXAMPLE_INVENTORY}" ]] || return 0
  cp "${EXAMPLE_INVENTORY}" "${DEFAULT_INVENTORY}" \
    && echo "Made your list of servers: ${DEFAULT_INVENTORY} (from the example)."
}

#######################################
# Checks this machine has what the tool needs. With --check: reports each
# thing and exits.
#######################################
check_setup() {
  local missing=0
  local to
  local t
  ok()   { [[ "${check_only}" == true ]] && printf '  [ OK ]  %-18s %s\n' "$1" "$2"; return 0; }
  note() { [[ "${check_only}" == true ]] && printf '  [NOTE]  %-18s %s\n' "$1" "$2"; return 0; }
  miss() { printf '  [MISS]  %-18s %s\n' "$1" "$2" >&2; missing=1; }
  [[ "${check_only}" == true ]] && echo "pkg-version-check - what this machine needs:"
  for t in ansible-playbook python3 ssh; do
    if command -v "${t}" >/dev/null; then
      ok "${t}" "$(command -v "${t}")"
    else
      case "${t}" in
        ansible-playbook) miss "${t}" "install Ansible (RHEL: sudo dnf install ansible-core; Ubuntu: sudo apt install ansible)" ;;
        python3)          miss "${t}" "install Python 3 (RHEL: sudo dnf install python3; Ubuntu: sudo apt install python3)" ;;
        ssh)              miss "${t}" "install the SSH client (openssh-clients / openssh-client)" ;;
      esac
    fi
  done
  # Not needed to start: an ssh-agent or ~/.ssh/config can provide the key.
  if [[ -e ~/.ssh/id_ed25519 || -e ~/.ssh/id_rsa || -e ~/.ssh/id_ecdsa ]]; then
    ok "SSH key" "in ~/.ssh/"
  else
    note "SSH key" "none in ~/.ssh/ - to make one:  ssh-keygen -t ed25519  (then ssh-copy-id each server)"
  fi
  if inventory="$(realpath -e "${inventory}" 2>/dev/null)"; then
    t="$(grep -cvE '^[[:space:]]*(#|;|\[|$)' "${inventory}")"
    if (( t > 0 )); then
      ok "inventory" "${inventory} (${t} server line(s))"
    else
      miss "inventory" "no servers listed yet in ${inventory}: one name per line (usage.txt, SETUP)"
    fi
  else
    miss "inventory" "file not found"
  fi
  to="$(email_to)"
  if [[ -n "${to}" ]]; then
    [[ "${to}" =~ ${EMAIL_RE} ]] && ok "email to" "${to}" \
      || miss "email to" "'${to}' does not look like an email address"
    t="$(setting pkg_sendmail_program)"
    [[ -x "${t:-/usr/sbin/sendmail}" ]] && ok "sendmail" "${t:-/usr/sbin/sendmail}" \
      || miss "sendmail" "${t:-/usr/sbin/sendmail} not found: no email can be sent (use --no-email)"
  fi
  if [[ "${check_only}" == true ]]; then
    (( missing )) && { echo "Something is missing: see the [MISS] lines."; exit 1; }
    echo "All there."
    echo
    echo "NEXT, to run it, type:   ${HERE}/pkg-version-check.sh java     (any word in the package names)"
    exit 0
  fi
  (( missing )) && die "something this tool needs is missing (the [MISS] lines above;" \
                       "./pkg-version-check.sh --check shows it all)"
  if [[ "${yes}" != true && ! -t 0 ]]; then
    die "no terminal to ask questions on - use --yes for unattended runs"
  fi
}

#######################################
# Asks for the word(s) when none were given on the command line.
#######################################
get_packages() {
  local answer
  local p
  if (( ${#packages[@]} == 0 )); then
    [[ "${yes}" == true ]] && die "give a word to look for, e.g. ./pkg-version-check.sh -y java"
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
    report_base="${HOME}/pkg-version-check-reports"
    report_note="(not inside the tool's folder)"
  else
    report_base="$(realpath "${PWD}")"
  fi
  report_dir="${report_base}/${stamp:0:4}-${stamp:4:2}-${stamp:6:2}-pkg-version-check"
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
  (( ${#hosts[@]} > 0 )) \
    || die "no servers selected - list them in ${inventory}" \
           "(one name per line; see usage.txt)${limit:+, and check --limit ${limit}}"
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
  row "Email" "${to:-no (--email ADDR to send it)}"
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
  export ANSIBLE_LOG_PATH="${report_dir}/pkg-version-check-${stamp}.log"
  settings="$(printf '%s\n' "${packages[@]}" | python3 -c '
import json, sys
print(json.dumps({"pkg_packages": sys.stdin.read().split(),
                  "pkg_run_stamp": sys.argv[1], "pkg_report_folder": sys.argv[2],
                  "pkg_refresh_metadata": sys.argv[3] == "true", "pkg_match": sys.argv[4],
                  "pkg_email_to": sys.argv[5]}))' \
    "${stamp}" "${report_dir}" "${refresh}" "${match}" "$(email_to)")" \
    || die "could not start (python3)"
  arguments=(-i "${inventory}" -e "${settings}")
  # The report is written on this machine ("localhost"): keep it in the limit.
  [[ -n "${limit}" ]] && arguments+=(--limit "${limit},localhost")
  if [[ "${refresh}" == true && ( "${yes}" != true || "${ask_password}" == true ) ]]; then
    arguments+=(--ask-become-pass)
  fi
  ansible-playbook "${arguments[@]}" "${extra[@]}" "${HERE}/ansible/pkg-version-check.yml"
}

main() {
  local rc
  parse_options "$@"
  make_inventory
  check_setup
  get_packages
  choose_report_folder
  find_servers
  show_summary
  run_playbook
  rc=$?
  echo
  echo "Reports and log: ${report_dir}/"
  if (( rc != 0 )); then
    echo "Some servers could not be checked: see the report (UNREACHABLE / FAILED),"
    echo "and usage.txt, \"WHEN SOMETHING GOES WRONG\"."
  fi
  echo
  echo "NEXT, to read the report, type:   less ${report_dir}/pkg-version-check-*-${stamp}.txt"
  echo "    (or open the .html or .pdf next to it; press q to leave less)"
  exit "${rc}"
}

main "$@"
