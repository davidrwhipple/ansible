#!/bin/bash
#
# procedure.sh - shared by the numbered step scripts (sourced, not run).
# The SAME file in kernel-report, pkg-version-validate and
# snap-patch-reboot-validate: what differs per tool (its name, its steps, its
# settings) is in lib/tool.sh, read first.
#
# Every tool has the same procedure:
#   1-requirements.sh    check / install what this machine needs   } prepare:
#   2-test-ssh.sh        test SSH: your key works on every server  } the same
#   3-test-email.sh      test email                                 } in all 3
#   4a-..., 4b-...       the tool's own steps (e.g. 4a-report-kernels.sh)

# The tool's own part: PROCEDURE_TOOL, PROCEDURE_STEPS and the rest.
# shellcheck source=lib/tool.sh
. "$(dirname "${BASH_SOURCE[0]}")/tool.sh"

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
for procedure_file in "${PROCEDURE_INPUT_FILES[@]}"; do
  procedure_input_file "${procedure_file}"
done
unset procedure_file

#######################################
# A step's script and what it does, from its label (1, 2, 3, 4a, 4b ...).
# Arguments:
#   The label.
# Outputs:
#   "script|text" to STDOUT; nothing for an unknown label.
#######################################
procedure_step() {
  local entry
  for entry in "${PROCEDURE_STEPS[@]}"; do
    [[ "${entry%%|*}" == "$1" ]] && { printf '%s\n' "${entry#*|}"; return 0; }
  done
  return 1
}

# How many steps: the number of the last one (4 for 4a ... 4d).
procedure_count() {
  local last="${PROCEDURE_STEPS[-1]%%|*}"
  printf '%s' "${last%%[a-z]*}"
}

#######################################
# Prints the procedure with this step marked.
# Arguments:
#   The step's label (1, 2, 3, 4a ...), and a title for it.
#######################################
procedure_banner() {
  local step="$1"
  local title="$2"
  local entry
  local label
  local script
  local text
  echo
  echo "${PROCEDURE_RULE}"
  echo " PROCEDURE STEP ${step} OF $(procedure_count): ${title}"
  echo
  for entry in "${PROCEDURE_STEPS[@]}"; do
    label="${entry%%|*}"
    script="${entry#*|}"; script="${script%%|*}"
    text="${entry##*|}"
    if [[ "${label}" == "${step}" ]]; then
      printf '   > %-26s %s   <- here\n' "${script}" "${text}"
    else
      printf '     %-26s %s\n' "${script}" "${text}"
    fi
    [[ "${label}" == "${PROCEDURE_ONCE}" ]] \
      && echo "     ------------------------------------------- (above: once; below: every time)"
  done
  echo "${PROCEDURE_RULE}"
}

#######################################
# Prints the NEXT line: exactly what to type, and why.
# Arguments:
#   The step to run next (its label: 1, 2, 3, 4a ...), then optional: what
#   to type after the script's name (e.g. --install), and a note.
#######################################
procedure_next() {
  local step="$1"
  local options="${2:-}"
  local note="${3:-}"
  local script
  script="$(procedure_step "${step}")"; script="${script%%|*}"
  local keep=""
  # The options that chose the servers in this step (-i FILE, and for the
  # tool's own runs -l / -r / -o) are kept: the next step must use the same
  # servers.
  [[ " ${PROCEDURE_SERVER_STEPS} " == *" ${step} "* ]] && keep="${PROCEDURE_KEEP_I:-}"
  [[ " ${PROCEDURE_RUN_STEPS} " == *" ${step} "* && -n "${PROCEDURE_KEEP_RUN:-}" ]] \
    && keep="${keep:+${keep} }${PROCEDURE_KEEP_RUN}"
  [[ "${step}" == "${PROCEDURE_RUN_EXAMPLE_STEP:-}" && -z "${options}${keep}" ]] \
    && options="${PROCEDURE_RUN_EXAMPLE:-}"
  options="${keep}${keep:+${options:+ }}${options}"
  # Typed in another folder: the script's full path ("./" would not find it).
  local where="./"
  [[ "$(pwd -P)" == "$(cd "${PROCEDURE_ANSIBLE}/.." && pwd -P)" ]] \
    || where="$(cd "${PROCEDURE_ANSIBLE}/.." && pwd)/"
  echo
  echo "NEXT (step ${step} of $(procedure_count)), type:   ${where}${script}${options:+ ${options}}"
  [[ -n "${note}" ]] && echo "    (${note})"
  return 0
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

#######################################
# The address the report goes to: --email ADDR, else the one step 3 tested
# (the <tool>_email_to setting in settings/settings.yml; from older
# versions: input/email.txt); none with --no-email, or when the send_email
# setting is false (then only --email sends).
# Arguments:
#   --email's value (may be ""), and true for --no-email.
# Outputs:
#   The address (or nothing) to STDOUT.
#######################################
procedure_email_to() {
  local saved="${PROCEDURE_ANSIBLE%/ansible}/input/email.txt"
  local to
  [[ "${2:-false}" == true ]] && return 0
  [[ -n "$1" ]] && { printf '%s' "$1"; return 0; }
  [[ "$(procedure_setting "${PROCEDURE_SEND_EMAIL_SETTING}" true)" == false ]] && return 0
  to="$(procedure_setting "${PROCEDURE_EMAIL_TO_SETTING}" "")"
  if [[ -n "${to}" ]]; then
    printf '%s' "${to}"
  elif [[ -s "${saved}" ]]; then
    head -n 1 "${saved}" | tr -d '[:space:]'
  fi
  return 0
}

#######################################
# The "Email" line of a run's summary: the address, or why there is none.
# Arguments:
#   --email's value (may be ""), and true for --no-email.
#######################################
procedure_email_row() {
  local to
  to="$(procedure_email_to "$@")"
  if [[ -n "${to}" ]]; then
    printf '%s' "${to}"
  elif [[ "${2:-false}" == true ]]; then
    printf '%s' "off (--no-email)"
  elif [[ "$(procedure_setting "${PROCEDURE_SEND_EMAIL_SETTING}" true)" == false ]]; then
    printf '%s' "off (${PROCEDURE_SEND_EMAIL_SETTING}: false in settings/settings.yml)"
  else
    printf '%s' "no (do step 3, ./3-test-email.sh, or give --email ADDR)"
  fi
}

#######################################
# One value from a request file (input/request.json: ticket, cc),
# unless it is a CHANGE-ME placeholder. A list (cc) comes out one per line.
# Arguments:
#   The request file ("" = none), and the value's name.
# Outputs:
#   The value (or nothing) to STDOUT.
#######################################
procedure_request_value() {
  [[ -n "$1" && -r "$1" ]] || return 0
  python3 - "$1" "$2" <<'PY' 2>/dev/null
import json, sys
try:
    value = json.load(open(sys.argv[1])).get(sys.argv[2], "")
except (ValueError, OSError, AttributeError):
    sys.exit(0)
for v in (value if isinstance(value, list) else [value]):
    v = str(v or "")
    if v and "CHANGE-ME" not in v:
        print(v)
PY
}

#######################################
# The list of servers to use when no -i FILE is given: the
# <tool>_inventory_file setting (settings/settings.yml), else
# input/inventory.ini. ~ is your home folder; a path that does not start
# with / is in the tool's folder.
# Outputs:
#   The file's path to STDOUT.
#######################################
procedure_default_inventory() {
  local folder="${PROCEDURE_ANSIBLE%/ansible}"
  local file
  file="$(sed -n "s/^${PROCEDURE_INVENTORY_SETTING}:[[:space:]]*[\"']\{0,1\}\([^\"'#]*\)[\"']\{0,1\}[[:space:]]*\(#.*\)\{0,1\}$/\1/p" \
    "${folder}/settings/settings.yml" 2>/dev/null | head -1 | sed 's/[[:space:]]*$//')"
  file="${file/#\~/${HOME}}"
  [[ -n "${file}" ]] || file="input/inventory.ini"
  [[ "${file}" == /* ]] || file="${folder}/${file}"
  printf '%s' "${file}"
}

#######################################
# The line of settings/settings.yml that holds the list-of-servers setting.
# Outputs:
#   The line number (1 if not found) to STDOUT.
#######################################
procedure_inventory_setting_line() {
  local line
  line="$(grep -n "^${PROCEDURE_INVENTORY_SETTING}:" \
    "${PROCEDURE_ANSIBLE%/ansible}/settings/settings.yml" 2>/dev/null | head -1 | cut -d: -f1)"
  printf '%s' "${line:-1}"
}

#######################################
# Saves a list of servers as the one every step uses (the setting in
# settings/settings.yml).
# Arguments:
#   The file (a full path).
# Returns:
#   0 if saved.
#######################################
procedure_save_inventory_setting() {
  procedure_save_setting "${PROCEDURE_INVENTORY_SETTING}" "${1/#${HOME}\//\~/}"
}

#######################################
# Saves one setting in settings/settings.yml: its line becomes
#   NAME: "VALUE"
# (the comments around it are kept).
# Arguments:
#   The setting's name, and its value.
# Returns:
#   0 if saved; 1 if settings.yml has no such setting.
#######################################
procedure_save_setting() {
  local settings="${PROCEDURE_ANSIBLE%/ansible}/settings/settings.yml"
  grep -q "^$1:" "${settings}" || return 1
  VALUE="$2" NAME="$1" python3 - "${settings}" <<'PY'
import os, re, sys
path = sys.argv[1]
text = open(path).read()
line = '%s: "%s"' % (os.environ["NAME"], os.environ["VALUE"].replace('"', '\\"'))
text = re.sub(r"(?m)^%s:.*$" % re.escape(os.environ["NAME"]), lambda m: line, text, count=1)
open(path, "w").write(text)
PY
}

#######################################
# Why Ansible cannot read a list of servers (an inventory file), if it
# cannot: e.g. "line 5: Expected key=value host variable assignment, got: ;"
# Arguments:
#   The file.
# Outputs:
#   The reason (nothing if the file reads fine) to STDOUT.
#######################################
procedure_inventory_error() {
  LC_ALL=C.UTF-8 ANSIBLE_INVENTORY_UNPARSED_WARNING=true \
    ansible-inventory -i "$1" --playbook-dir "${PROCEDURE_ANSIBLE}" --list 2>&1 >/dev/null \
    | tr '\n' ' ' | sed 's/\[WARNING\]:/\n/g' \
    | sed -n "s/.*${1##*/}:\([0-9][0-9]*\): *\(.*\)/line \1: \2/p" \
    | sed 's/[[:space:]]\{2,\}/ /g; s/[[:space:]]*$//' | head -n 1
}

#######################################
# Says that a list of servers (an inventory file) was not found, and the
# input/ file of that name if there is one ("-i other.ini" typed in the
# tool's folder, for input/other.ini).
# Arguments:
#   The file as given.
# Outputs:
#   The lines to STDERR.
#######################################
procedure_inventory_missing() {
  local given="$1"
  local folder="${PROCEDURE_ANSIBLE%/ansible}"
  echo "The list of servers was not found: ${given}" >&2
  [[ "${given}" == /* ]] || echo "  (looked for: $(pwd)/${given})" >&2
  if [[ "${given}" != */* && -f "${folder}/input/${given}" ]]; then
    echo "  Did you mean:   -i input/${given}" >&2
  else
    echo "  Type the full path of the file, e.g.  -i ~/lists/servers.ini" >&2
    echo "  (or leave -i out to use input/inventory.ini)" >&2
  fi
}

# Result lines, lined up like 1-requirements.sh.
procedure_ok()   { printf '  [ OK ]  %-22s %s\n' "$1" "${*:2}"; }
procedure_fail() { printf '  [FAIL]  %-22s %s\n' "$1" "${*:2}"; }
procedure_warn() { printf '  [WARN]  %-22s %s\n' "$1" "${*:2}"; }
