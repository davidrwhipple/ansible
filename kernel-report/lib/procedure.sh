#!/bin/bash
#
# procedure.sh - shared by the 4 numbered scripts (sourced, not run).
# (The same as pkg-version-check's lib/procedure.sh, and built like
# snap-patch-reboot-check's: only the tool's name and the steps differ.)
#
# The procedure, in order:
#   1-requirements.sh    check / install what this machine needs
#   2-test-ssh.sh        test SSH: your key works on every server
#   3-test-email.sh      email: send a test email (or: there is none)
#   4-run.sh             the run: the report (changes nothing on the servers)
# Steps 1-3 are set up once (run one again when something changes);
# 4 is run every time.

readonly PROCEDURE_TOOL="kernel-report"
# What to type for a run (step 4), e.g. in NEXT lines.
readonly PROCEDURE_RUN_EXAMPLE=""
# The settings (settings/settings.yml) for email.
readonly PROCEDURE_SENDMAIL_SETTING="kernel_sendmail_program"
readonly PROCEDURE_EMAIL_SETTING="kernel_email_to"

# Script name and what it does, in order.
readonly PROCEDURE_STEPS=(
  "1-requirements.sh|check / install what this machine needs"
  "2-test-ssh.sh|test SSH: your key works on every server"
  "3-test-email.sh|email: send a test email"
  "4-run.sh|the run: the kernel report (changes nothing)"
)
readonly PROCEDURE_ONCE=3   # steps 1 to this one: once; the rest: every time
# The steps that take -i FILE (the list of servers), and the runs, which
# also take -l, -r and -o: procedure_next keeps those options for them.
readonly PROCEDURE_SERVER_STEPS="2 3 4"
readonly PROCEDURE_RUN_STEPS="4"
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

#######################################
# Prints the procedure with this step marked.
# Arguments:
#   The step number, and a title for it.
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
    (( i + 1 == PROCEDURE_ONCE )) && echo "     ------------------------------------------- (above: once; below: every time)"
  done
  echo "${PROCEDURE_RULE}"
}

#######################################
# Prints the NEXT line: exactly what to type, and why.
# Arguments:
#   The step to run next, then optional: what to type after the script's
#   name (e.g. --install), and a note.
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
  (( step == ${#PROCEDURE_STEPS[@]} )) && [[ -z "${options}" ]] \
    && options="${PROCEDURE_RUN_EXAMPLE}"
  echo
  echo "NEXT (step ${step} of ${#PROCEDURE_STEPS[@]}), type:   ${where}${script}${options:+ ${options}}"
  [[ -n "${note}" ]] && echo "    (${note})"
  return 0
}

#######################################
# The servers in an inventory (every group), one per line:
#   name <TAB> address <TAB> SSH user
# Arguments:
#   The inventory file.
# Outputs:
#   The lines to STDOUT; nothing if there are no servers.
#######################################
procedure_servers() {
  LC_ALL=C.UTF-8 ansible-inventory -i "$1" --playbook-dir "${PROCEDURE_ANSIBLE}" --list 2>/dev/null \
    | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except ValueError:
    sys.exit(0)
hostvars = data.get("_meta", {}).get("hostvars", {})
seen = []
for group, value in data.items():
    if group != "_meta" and isinstance(value, dict):
        for host in value.get("hosts", []):
            if host not in seen and host != "localhost":
                seen.append(host)
for host in seen:
    v = hostvars.get(host, {})
    # ip= (or ansible_host= written on the line itself; the one from
    # settings.yml is only a "{{ ... }}" formula here)
    address = v.get("ip") or ""
    if not address:
        a = str(v.get("ansible_host", ""))
        address = a if a and "{{" not in a else host
    print("\t".join([host, address, str(v.get("ansible_user") or sys.argv[1])]))
' "${USER:-$(id -un)}"
}

#######################################
# One setting's value as written in settings/settings.yml (simple values
# only: a word or a "quoted string").
# Arguments:
#   The setting's name.
#######################################
procedure_setting() {
  sed -n "s/^$1:[[:space:]]*\"\{0,1\}\([^\"#]*\)\"\{0,1\}[[:space:]]*\(#.*\)\{0,1\}$/\1/p" \
    "${PROCEDURE_ANSIBLE%/ansible}/settings/settings.yml" | head -1 | sed 's/[[:space:]]*$//'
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
