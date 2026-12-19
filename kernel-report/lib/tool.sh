#!/bin/bash
#
# tool.sh - what is kernel-report's own in the procedure (sourced by
# lib/procedure.sh, which is the same file in all three tools).

readonly PROCEDURE_TOOL="kernel-report"

# The steps, in order: label | script | what it does.
readonly PROCEDURE_STEPS=(
  "1|1-requirements.sh|check / install what this machine needs"
  "2|2-test-ssh.sh|test SSH: your key works on every server"
  "3|3-test-email.sh|test email: send a test email"
  "4a|4a-report-kernels.sh|the kernel report (changes nothing)"
)
readonly PROCEDURE_ONCE="3"   # this step and the ones above: once; below: every time
# The steps that take -i FILE (the list of servers), and the tool's own
# runs, which also take -l, -r and -o: procedure_next keeps those options.
readonly PROCEDURE_SERVER_STEPS="2 3 4a"
readonly PROCEDURE_RUN_STEPS="4a"
# What to type after the script's name for a first run, in NEXT lines.
readonly PROCEDURE_RUN_EXAMPLE_STEP="4a"
readonly PROCEDURE_RUN_EXAMPLE=""
# The settings (settings/settings.yml) for email.
readonly PROCEDURE_SENDMAIL_SETTING="kernel_sendmail_program"
readonly PROCEDURE_INVENTORY_SETTING="kernel_inventory_file"
readonly PROCEDURE_SEND_EMAIL_SETTING="kernel_send_email"
readonly PROCEDURE_EMAIL_TO_SETTING="kernel_email_to"
# The quick checks of steps 2 and later that 1-requirements.sh --preflight
# runs before every step-4 run (as well as step 1's).
readonly PROCEDURE_PREFLIGHT_CHECKS=(2a-ssh-key.sh 3a-mail.sh)
# Your own files in input/ (made from their .example files the first time).
readonly PROCEDURE_INPUT_FILES=(inventory.ini request.json)
# How 2-test-ssh.sh shows the list of servers to type.
readonly PROCEDURE_SERVERS_HOW="one per line (RHEL and Ubuntu mixed)"
readonly PROCEDURE_SERVERS_EXAMPLE=("rhel01.example.com" "ubuntu01.example.com")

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
#   The setting's name, and optional: the default (if it is not set).
#######################################
procedure_setting() {
  local value
  value="$(sed -n "s/^$1:[[:space:]]*\"\{0,1\}\([^\"#]*\)\"\{0,1\}[[:space:]]*\(#.*\)\{0,1\}$/\1/p" \
    "${PROCEDURE_ANSIBLE%/ansible}/settings/settings.yml" | head -1 | sed 's/[[:space:]]*$//')"
  printf '%s' "${value:-${2:-}}"
}
