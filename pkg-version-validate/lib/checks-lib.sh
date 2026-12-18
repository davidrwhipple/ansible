#!/bin/bash
#
# checks-lib.sh - shared by the scripts in checks/ (sourced, not run).
# The same file in all three tools (kernel-report, pkg-version-validate,
# snap-patch-reboot-validate). A tool's own checks helpers, if it has any, are
# in lib/tool-checks.sh (read at the end).
#
# Every check prints result lines and exits:
#   0  nothing required is missing ([WARN] lines are allowed)
#   1  something required is missing ([MISS] or [FAIL] lines)
#   2  wrong usage
# When CHECK_NEEDS names a file, what could be installed is added to it, one
# per line ("package NAME", "sources-ok", or a tool's own, e.g. "govc"):
# 1-requirements.sh reads it for --install.

# shellcheck disable=SC2034  # some values are used by the checks only
TOOL_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly TOOL_FOLDER
readonly MIN_ANSIBLE=2.12      # oldest ansible-core that works (tested: 2.16)

# shellcheck source=lib/procedure.sh
. "${TOOL_FOLDER}/lib/procedure.sh"

# The program that sends email (settings/settings.yml).
SENDMAIL="$(procedure_setting "${PROCEDURE_SENDMAIL_SETTING}" /usr/sbin/sendmail)"
readonly SENDMAIL

fails=0              # [MISS] / [FAIL] lines
warnings=0           # [WARN] lines
inventory="$(procedure_default_inventory)"   # -i FILE, else the setting

# This system (see find_os).
os_id=""
os_major=""
os_name="unknown"
family=""            # "rhel", "ubuntu" or "" (not supported)
install_command=""

#######################################
# Result lines.
# Arguments:
#   The label, then the text (pieces are joined with spaces).
#######################################
ok() {
  printf '  [ OK ]  %-29s %s\n' "$1" "${*:2}"
}
miss() {
  printf '  [MISS]  %-29s %s\n' "$1" "${*:2}"
  fails=$(( fails + 1 ))
}
fail() {
  printf '  [FAIL]  %-29s %s\n' "$1" "${*:2}"
  fails=$(( fails + 1 ))
}
warn() {
  printf '  [WARN]  %-29s %s\n' "$1" "${*:2}"
  warnings=$(( warnings + 1 ))
}
info() {
  printf '          %-29s %s\n' "" "$*"
}

#######################################
# Records something --install could add (see the file header).
# Arguments:
#   "package NAME" or "sources-ok".
#######################################
need() {
  [[ -n "${CHECK_NEEDS:-}" ]] && echo "$*" >> "${CHECK_NEEDS}"
  return 0
}

#######################################
# Is version A the same as or newer than version B?
# Arguments:
#   A, B
#######################################
version_ge() {
  [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]
}

#######################################
# Which system this is, from /etc/os-release. Sets os_id, os_major,
# os_name, family and install_command.
#######################################
find_os() {
  if [[ -r /etc/os-release ]]; then
    # shellcheck source=/dev/null
    os_id="$(. /etc/os-release; echo "${ID:-}")"
    os_major="$(. /etc/os-release; echo "${VERSION_ID%%.*}")"
    os_name="$(. /etc/os-release; echo "${PRETTY_NAME:-${ID:-} ${VERSION_ID:-}}")"
  fi
  case "${os_id}:${os_major}" in
    rhel:8|rhel:9|rhel:10|rocky:8|rocky:9|rocky:10 \
      |almalinux:8|almalinux:9|almalinux:10|ol:8|ol:9|ol:10 \
      |centos:8|centos:9|centos:10)
      family=rhel
      ;;
    ubuntu:20|ubuntu:22|ubuntu:24|ubuntu:26)
      family=ubuntu
      ;;
  esac
  if [[ "${family}" == ubuntu ]]; then
    install_command="sudo apt-get install -y"
  else
    install_command="sudo dnf install -y"
  fi
}

#######################################
# Reads the options every check accepts: -i INVENTORY and -h. A check's
# own options are passed in CHECK_OPTIONS as "flag=variable" pairs, e.g.
# "--fix=fix" sets fix=true.
# Arguments:
#   The command line.
#######################################
check_options() {
  local pair
  local matched
  while (( $# > 0 )); do
    matched=false
    for pair in ${CHECK_OPTIONS:-}; do
      if [[ "$1" == "${pair%%=*}" ]]; then
        printf -v "${pair#*=}" '%s' true
        matched=true
      fi
    done
    if [[ "${matched}" == false ]]; then
      case "$1" in
        -i|--inventory)
          [[ -n "${2:-}" ]] || { echo "-i needs a file" >&2; exit 2; }
          [[ -f "$2" ]] || { procedure_inventory_missing "$2"; exit 2; }
          inventory="$2"
          printf -v PROCEDURE_KEEP_I -- '-i %q' "$2"
          shift
          ;;
        -h|--help)
          sed -n '2,/^set -uo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
          exit 0
          ;;
        *) echo "Unknown option: $1 - to see every option, type:   ${0##*/} --help" >&2; exit 2 ;;
      esac
    fi
    shift
  done
}

#######################################
# The servers of the inventory (see procedure_servers), or a [MISS] line
# and exit 1 if there are none.
# Outputs:
#   Sets the array servers.
#######################################
read_servers() {
  [[ -r "${inventory}" ]] || { miss "inventory" "cannot read ${inventory}"; exit 1; }
  mapfile -t servers < <(procedure_servers "${inventory}")
  if (( ${#servers[@]} == 0 )); then
    miss "servers" "none listed yet in ${inventory#"${TOOL_FOLDER}"/} - type:" \
      " ./2-test-ssh.sh   (it helps you list them)"
    exit 1
  fi
}

#######################################
# Runs a command on a server with the SSH key only (no questions).
# Arguments:
#   user@address, then the command.
#######################################
on_server() {
  local target="$1"
  shift
  ssh -n -o BatchMode=yes -o ConnectTimeout=10 "${target}" "$@"
}

#######################################
# Exits with the check's result (see the file header).
#######################################
check_done() {
  (( fails == 0 ))
  exit $?
}

# The tool's own checks helpers, if any (snap-patch-reboot-validate: vCenter).
if [[ -r "${TOOL_FOLDER}/lib/tool-checks.sh" ]]; then
  # shellcheck source=/dev/null
  . "${TOOL_FOLDER}/lib/tool-checks.sh"
fi
