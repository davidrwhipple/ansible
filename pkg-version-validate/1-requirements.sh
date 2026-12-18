#!/bin/bash
#
# 1-requirements.sh - PROCEDURE STEP 1: check this machine.
#
# Checks, and if you ask installs, what this tool needs on this machine (the
# Ansible host: the machine you run the tool on).
# It runs these checks, in order (each is a small script you can also run
# alone):
#   checks/1a-system.sh     is this machine's system supported?
#   checks/1b-software.sh   is the software installed? (ansible, python3...)
#   checks/1c-network.sh    can it download? (slow, up to 2 minutes: only
#                           with --install, when something is missing)
#
# Usage:
#   ./1-requirements.sh                check; lists what is missing
#   ./1-requirements.sh --install      check, then install what is missing
#                                      (asks first; uses sudo dnf or sudo
#                                      apt-get)
#   ./1-requirements.sh --install --yes   the same, without asking
#   ./1-requirements.sh --no-network   with --install: skip the download check
#   ./1-requirements.sh -h | --help
#
# Before every run, 4a-report-packages.sh runs this script with --no-network --preflight:
# then it also runs the quick checks of the later steps
# (PROCEDURE_PREFLIGHT_CHECKS in lib/tool.sh: the SSH key, mail), and
# leaves out the procedure banner and the NEXT line.
#
# Exit status: 0 = everything required is present, 1 = something is missing.

set -uo pipefail
export LC_ALL=C.UTF-8          # Ansible insists on a UTF-8 locale

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # this script's folder
readonly HERE
# shellcheck source=lib/checks-lib.sh
. "${HERE}/lib/checks-lib.sh"

original_options=("$@")

# Options.
install=false        # --install given?
yes=false            # --yes given (do not ask)?
network=true         # false with --no-network (never run checks/1c-network.sh)
preflight=false      # --preflight: before a run (see the header)

# What the checks found (from the checks' CHECK_NEEDS file).
missing_packages=()  # packages to install for required tools
package_sources_ok=false  # package sources reachable?

#######################################
# Asks a yes/no question until it gets y, yes, n or no (any case). With
# --yes it answers yes without asking.
# Arguments:
#   The question.
# Returns:
#   0 for yes, 1 for no.
#######################################
yesno() {
  [[ "${yes}" == true ]] && return 0
  procedure_yesno "$1"
}

#######################################
# Reads the command line.
#######################################
parse_options() {
  while (( $# > 0 )); do
    case "$1" in
      --install) install=true ;;
      -y|--yes)  yes=true ;;
      --no-network) network=false ;;
      --preflight) preflight=true ;;
      -h|--help)                      # print the header above
        sed -n '2,/^set -uo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
        exit 0
        ;;
      *)
        echo "Unknown option: $1 (see --help)" >&2
        exit 2
        ;;
    esac
    shift
  done
}

#######################################
# Runs one check from checks/, shows its lines and adds up its results.
# Arguments:
#   The check's file name, e.g. 1b-software.sh.
#######################################
run_check() {
  local out
  echo
  out="$(CHECK_NEEDS="${needs_file}" "${HERE}/checks/$1" 2>&1)"
  printf '%s\n' "${out}"
  fails=$(( fails + $(grep -cE '^  \[(MISS|FAIL)\]' <<<"${out}") ))
  warnings=$(( warnings + $(grep -cE '^  \[WARN\]' <<<"${out}") ))
}

#######################################
# Reads what the checks said could be installed.
#######################################
read_needs() {
  local kind
  local name
  while read -r kind name; do
    case "${kind}" in
      package)    missing_packages+=("${name}") ;;
      sources-ok) package_sources_ok=true ;;
    esac
  done < "${needs_file}"
}

#######################################
# Installs packages with this system's package tool.
# Arguments:
#   The package names.
#######################################
install_packages() {
  if [[ "${family}" == rhel ]]; then
    sudo dnf install -y "$@"
    return
  fi
  # Ubuntu 20.04's own ansible is too old: use the official Ansible PPA there.
  if [[ "${os_major}" == 20 ]] \
     && printf '%s\n' "$@" | grep -qx ansible-core; then
    sudo apt-get install -y software-properties-common \
      && sudo add-apt-repository -y ppa:ansible/ansible
  fi
  sudo apt-get update \
    && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
}

#######################################
# With --install: shows what is missing, asks, installs it, then runs this
# script again from the start to show the new state.
#######################################
install_missing() {
  # each package once
  mapfile -t missing_packages < <(printf '%s\n' "${missing_packages[@]}" \
    | sort -u | sed '/^$/d')
  [[ "${install}" == true ]] || return 0
  (( ${#missing_packages[@]} == 0 )) && return 0
  echo
  echo "To install:"
  echo "  ${install_command} ${missing_packages[*]}"
  echo
  yesno "Install now?" || return 0
  if [[ "${package_sources_ok}" != true ]]; then
    echo "  package sources look unreachable - trying anyway (a local" \
      "mirror may still work)"
  fi
  install_packages "${missing_packages[@]}" \
    || echo "  install failed - see above"
  echo
  echo "Checking again:"
  exec "$0" "${original_options[@]}"
}

#######################################
# The last lines: everything present, or what is missing, and what next.
#######################################
summary() {
  echo
  if (( fails == 0 )); then
    if (( warnings > 0 )); then
      echo "All requirements present (${warnings} warning(s) above -" \
        "optional or advice)."
    else
      echo "All requirements present."
    fi
    if [[ "${preflight}" != true ]]; then
      procedure_next 2
    fi
    exit 0
  fi
  if (( warnings > 0 )); then
    echo "${fails} requirement(s) missing, ${warnings} warning(s)."
  else
    echo "${fails} requirement(s) missing."
  fi
  [[ "${preflight}" == true ]] && exit 1
  if (( ${#missing_packages[@]} > 0 )); then
    procedure_next 1 --install "installs what is missing; it asks first"
  else
    echo "Fix the [MISS] lines above (usage.txt, \"WHEN SOMETHING GOES WRONG\" helps), then:"
    procedure_next 1
  fi
  exit 1
}

main() {
  parse_options "$@"
  [[ "${preflight}" == true ]] \
    || procedure_banner 1 "check this machine (1-requirements.sh)"
  needs_file="$(mktemp)"
  trap 'rm -f "${needs_file}"' EXIT
  echo
  echo "${PROCEDURE_TOOL} - requirements on" \
    "$(hostname -f 2>/dev/null || hostname)"
  run_check 1a-system.sh
  (( fails > 0 )) && summary           # unsupported system: nothing else
  find_os
  run_check 1b-software.sh
  read_needs
  # The download check is slow (dnf / apt fetch every package list, up to
  # 2 minutes): only when something is about to be installed.
  if [[ "${install}" == true && "${network}" == true ]] && { (( ${#missing_packages[@]} > 0 )); }; then
    run_check 1c-network.sh
    read_needs                          # again: what the download check found
  fi
  if [[ "${preflight}" == true ]]; then
    for check in "${PROCEDURE_PREFLIGHT_CHECKS[@]}"; do
      run_check "${check}"
    done
  fi
  install_missing
  summary
}

main "$@"
