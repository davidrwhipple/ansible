#!/bin/bash
#
# procedure.sh - shared by the 7 numbered scripts (sourced, not run).
#
# The procedure, in order:
#   1-requirements.sh    check / install what this machine needs
#   2-setup-vcenter.sh   connect to vCenter
#   3-test-ssh.sh        test SSH: your key works on every server
#   4-test-email.sh      email: send a test email (or: there is none)
#   5-check-servers.sh   check every server: SSH, sudo, system, VM
#   6-dry-run.sh         practice run: changes nothing
#   7-run.sh             the real run: snapshot, update, reboot, check
# Steps 1-5 are set up once (run one again when something changes);
# 6 and 7 are run every time you patch.

# Script name and what it does, in order.
readonly PROCEDURE_STEPS=(
  "1-requirements.sh|check / install what this machine needs"
  "2-setup-vcenter.sh|connect to vCenter"
  "3-test-ssh.sh|test SSH: your key works on every server"
  "4-test-email.sh|email: send a test email"
  "5-check-servers.sh|check every server: SSH, sudo, system, VM"
  "6-dry-run.sh|practice run: changes nothing"
  "7-run.sh|the real run: snapshot, update, reboot, check"
)
# The steps that take -i FILE (the list of servers), and the runs, which
# also take -l, -r and -o: procedure_next keeps those options for them.
readonly PROCEDURE_SERVER_STEPS="3 4 5 6 7"
readonly PROCEDURE_RUN_STEPS="6 7"
# The ansible folder: its group_vars/all.yml is settings/settings.yml.
PROCEDURE_ANSIBLE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../ansible" && pwd)"
readonly PROCEDURE_ANSIBLE
readonly PROCEDURE_RULE="=============================================================================="

# Your own input files are not in git (a git pull never changes them):
# the first time, make each one from the .example file next to it.
procedure_input_file() {
  local file="${PROCEDURE_ANSIBLE%/ansible}/input/$1"
  local example="${file%.*}.example.${file##*.}"
  if [[ ! -e "${file}" && -e "${example}" ]]; then
    cp "${example}" "${file}" && echo "Made input/$1 (from input/${example##*/})."
  fi
}
procedure_input_file inventory.ini
procedure_input_file request.json

#######################################
# Says where the vCenter datacenter is chosen (file, line, and the vi
# command that opens it there), then one line to copy per datacenter.
# Arguments:
#   The datacenter names.
#######################################
procedure_datacenter_lines() {
  local file="${PROCEDURE_ANSIBLE%/ansible}/settings/settings.yml"
  local line
  line="$(grep -n '^patch_vcenter_datacenter:' "${file}" 2>/dev/null \
    | head -1 | cut -d: -f1)"
  file="${file/#${HOME}\//\~/}"
  echo "It is chosen on line ${line:-?} of the settings file. To open it there, type:"
  echo "    vi +${line:-1} ${file}"
  echo "and put the line of the one with your servers in place of that line:"
  echo
  printf '    patch_vcenter_datacenter: "%s"\n' "$@"
}

#######################################
# Prints the procedure with this step marked.
# Arguments:
#   The step number (1-7), and a title for it.
#######################################
procedure_banner() {
  local step="$1"
  local title="$2"
  local i
  local script
  local text
  echo
  echo "${PROCEDURE_RULE}"
  echo " PROCEDURE STEP ${step} OF ${#PROCEDURE_STEPS[@]}: ${title}"
  echo
  for (( i = 0; i < ${#PROCEDURE_STEPS[@]}; i++ )); do
    script="${PROCEDURE_STEPS[i]%%|*}"
    text="${PROCEDURE_STEPS[i]#*|}"
    if (( i + 1 == step )); then
      printf '   > %-20s %s   <- here\n' "${script}" "${text}"
    else
      printf '     %-20s %s\n' "${script}" "${text}"
    fi
    (( i == 4 )) && echo "     ------------------------------------------- (above: once; below: every time)"
  done
  echo "${PROCEDURE_RULE}"
}

#######################################
# Prints the NEXT line: exactly what to type, and why.
# Arguments:
#   The step to run next (1-7), then optional: what to type after the
#   script's name (e.g. --install), and a note.
#######################################
procedure_next() {
  local step="$1"
  local options="${2:-}"
  local note="${3:-}"
  local script="${PROCEDURE_STEPS[step - 1]%%|*}"
  local keep=""
  # The options that chose the servers in this step (-i FILE, and for the
  # runs -l / -r / -o) are kept: the next step must use the same servers.
  [[ " ${PROCEDURE_SERVER_STEPS} " == *" ${step} "* ]] && keep="${PROCEDURE_KEEP_I:-}"
  [[ " ${PROCEDURE_RUN_STEPS} " == *" ${step} "* ]] \
    && keep="${keep:+${keep} }${PROCEDURE_KEEP_RUN:-}"
  options="${keep}${keep:+${options:+ }}${options}"
  # Typed in another folder: the script's full path ("./" would not find it).
  local where="./"
  [[ "$(pwd -P)" == "$(cd "${PROCEDURE_ANSIBLE}/.." && pwd -P)" ]] \
    || where="$(cd "${PROCEDURE_ANSIBLE}/.." && pwd)/"
  echo
  echo "NEXT (step ${step} of ${#PROCEDURE_STEPS[@]}), type:   ${where}${script}${options:+ ${options}}"
  [[ -n "${note}" ]] && echo "    (${note})"
  return 0
}

#######################################
# The servers in an inventory (the names on their own, or under
# [patch_targets]), one per line:
#   name <TAB> address <TAB> SSH user <TAB> VM name
# Arguments:
#   The inventory file.
# Outputs:
#   The lines to STDOUT; nothing if there are no servers.
#######################################
procedure_servers() {
  LC_ALL=C.UTF-8 ansible-inventory -i "$1" --playbook-dir "${PROCEDURE_ANSIBLE}" --list 2>/dev/null \
    | jq -r --arg me "${USER:-$(id -un)}" '
        . as $all
        | ((.ungrouped.hosts // []) + (.patch_targets.hosts // []))[]
        | . as $h | ($all._meta.hostvars[$h] // {}) as $v
        | [$h,
           # ip= (or ansible_host= written on the line itself; the one
           # from settings.yml is only a "{{ ... }}" formula here)
           ($v.ip // (($v.ansible_host // "") as $a
              | if $a == "" or ($a | contains("{{")) then null else $a end)
            // $h),
           ($v.ansible_user // $me),
           ($v.vm_name // ($h | split(".")[0]))]
        | @tsv'
}

#######################################
# The value of one setting for the servers (inventory or
# settings/settings.yml), as the first server sees it - or, with no servers
# listed yet, as settings/settings.yml says; the default if not set.
# Arguments:
#   The inventory file, the setting, the default.
#######################################
procedure_setting() {
  local value
  local list="$1"
  # No servers listed yet (setup steps 1 to 3): read settings.yml through a
  # stand-in server, so the settings still count.
  [[ -n "$(procedure_servers "$1")" ]] || list="settings-only,"
  value="$(LC_ALL=C.UTF-8 ansible-inventory -i "${list}" --playbook-dir "${PROCEDURE_ANSIBLE}" --list 2>/dev/null \
    | jq -r --arg k "$2" '
        ((.ungrouped.hosts // []) + (.patch_targets.hosts // []))[0] as $h
        | if $h then (._meta.hostvars[$h][$k] // empty) else empty end
        | if type == "string" then . else tojson end')"
  printf '%s' "${value:-$3}"
}

#######################################
# Asks a yes/no question until it gets y, yes, n or no (any case).
# Arguments:
#   The question.
# Returns:
#   0 for yes, 1 for no (or no terminal).
#######################################
procedure_yesno() {
  local answer
  while true; do
    read -e -r -p "$1 [y/n]: " answer || return 1
    case "${answer,,}" in
      y|yes) return 0 ;;
      n|no)  return 1 ;;
    esac
  done
}

# Result lines, lined up like 1-requirements.sh.
procedure_ok()   { printf '  [ OK ]  %-22s %s\n' "$1" "${*:2}"; }
procedure_fail() { printf '  [FAIL]  %-22s %s\n' "$1" "${*:2}"; }
procedure_warn() { printf '  [WARN]  %-22s %s\n' "$1" "${*:2}"; }
