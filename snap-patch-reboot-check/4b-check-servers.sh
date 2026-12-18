#!/bin/bash
#
# 4b-check-servers.sh - PROCEDURE STEP 4b: check every server.
#
# Changes nothing. For every server in input/inventory.ini it runs these checks,
# in order (each is a small script you can also run alone):
#   checks/2b-ssh-login.sh        can you log in with your SSH key?
#   checks/4b1-sudo.sh             may you use sudo there?
#   checks/4b2-system.sh           is its system supported (and not this machine)?
#   checks/4b3-vm.sh               is its VM found in vCenter?
#   checks/4b4-vcenter-rights.sh   may the vCenter login snapshot that VM?
# Run it again after adding servers, or when something has changed.
#
# Usage:
#   ./4b-check-servers.sh               uses input/inventory.ini (in this folder)
#   ./4b-check-servers.sh -i OTHER.ini  another list of servers
#   ./4b-check-servers.sh -h | --help
#
# Before every run, 4c-practice-patching.sh and 4d-patch-servers.sh run it with --preflight (no
# banner, no NEXT line): a run starts only when every server passes.
#
# Exit status: 0 = every server is ready, 1 = not (yet).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # this script's folder
readonly HERE
# shellcheck source=lib/checks-lib.sh
. "${HERE}/lib/checks-lib.sh"
preflight=false
CHECK_OPTIONS="--preflight=preflight"
check_options "$@"

readonly CHECKS=(2b-ssh-login.sh 4b1-sudo.sh 4b2-system.sh 4b3-vm.sh
                 4b4-vcenter-rights.sh)

main() {
  local check
  local out
  local bad=0
  local warned=0
  [[ "${preflight}" == true ]] \
    || { procedure_banner 4b "check every server (4b-check-servers.sh) - changes nothing"; echo; }
  echo "Servers from: ${inventory}"
  for check in "${CHECKS[@]}"; do
    echo
    out="$("${HERE}/checks/${check}" -i "${inventory}" 2>&1)"
    printf '%s\n' "${out}"
    bad=$(( bad + $(grep -cE '^  \[(MISS|FAIL)\]' <<<"${out}") ))
    warned=$(( warned + $(grep -cE '^  \[WARN\]' <<<"${out}") ))
    # No servers listed: the other checks would only say the same.
    grep -q '^  \[MISS\]  servers ' <<<"${out}" && break
  done
  echo
  if (( bad == 0 )); then
    if (( warned > 0 )); then
      echo "Every server is ready (${warned} warning(s) above: read them)."
    else
      echo "Every server is ready."
    fi
    [[ "${preflight}" == true ]] \
      || procedure_next 4c "" "practice patching: it changes nothing"
    exit 0
  fi
  echo "${bad} problem(s) above. Each line says what to do; then check again."
  [[ "${preflight}" == true ]] || procedure_next 4b "" "again, after fixing them"
  exit 1
}

main
