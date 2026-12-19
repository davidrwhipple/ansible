#!/bin/bash
#
# tool.sh - what is snap-patch-reboot-validate's own in the procedure (sourced by
# lib/procedure.sh, which is the same file in all three tools).

readonly PROCEDURE_TOOL="snap-patch-reboot-validate"

# The steps, in order: label | script | what it does.
readonly PROCEDURE_STEPS=(
  "1|1-requirements.sh|check / install what this machine needs"
  "2|2-test-ssh.sh|test SSH: your key works on every server"
  "3|3-test-email.sh|test email: send a test email"
  "4a|4a-setup-vcenter.sh|connect to vCenter"
  "4b|4b-check-servers.sh|check every server: SSH, sudo, system, VM"
  "4c|4c-practice-patching.sh|practice patching: changes nothing"
  "4d|4d-patch-servers.sh|patch: snapshot, update, reboot, validate"
)
readonly PROCEDURE_ONCE="4b"   # this step and the ones above: once; below: every time
# The steps that take -i FILE (the list of servers), and the tool's own
# runs, which also take -l, -r and -o: procedure_next keeps those options.
readonly PROCEDURE_SERVER_STEPS="2 3 4b 4c 4d"
readonly PROCEDURE_RUN_STEPS="4c 4d"
# What to type after the script's name for a first run, in NEXT lines.
readonly PROCEDURE_RUN_EXAMPLE_STEP=""
readonly PROCEDURE_RUN_EXAMPLE=""
# The settings (settings/settings.yml) for email.
readonly PROCEDURE_SENDMAIL_SETTING="snap_sendmail_program"
readonly PROCEDURE_INVENTORY_SETTING="snap_inventory_file"
readonly PROCEDURE_SEND_EMAIL_SETTING="snap_send_email"
readonly PROCEDURE_EMAIL_TO_SETTING="snap_email_to"
# The quick checks of steps 2 and later that 1-requirements.sh --preflight
# runs before every step-4 run (as well as step 1's).
readonly PROCEDURE_PREFLIGHT_CHECKS=(2a-ssh-key.sh 3a-mail.sh 4a1-vcenter-login.sh)
# Your own files in input/ (made from their .example files the first time).
readonly PROCEDURE_INPUT_FILES=(inventory.ini request.json)
# How 2-test-ssh.sh shows the list of servers to type.
readonly PROCEDURE_SERVERS_HOW="one per line, in the order to patch them"
readonly PROCEDURE_SERVERS_EXAMPLE=("app01.example.com" "db01.example.com")

#######################################
# Says where the vCenter datacenter is chosen (file, line, and the vi
# command that opens it there), then one line to copy per datacenter.
# Arguments:
#   The datacenter names.
#######################################
procedure_datacenter_lines() {
  local file="${PROCEDURE_ANSIBLE%/ansible}/settings/settings.yml"
  local line
  line="$(grep -n '^snap_vcenter_datacenter:' "${file}" 2>/dev/null \
    | head -1 | cut -d: -f1)"
  file="${file/#${HOME}\//\~/}"
  echo "It is chosen on line ${line:-?} of the settings file. To open it there, type:"
  echo "    vi +${line:-1} ${file}"
  echo "and put the line of the one with your servers in place of that line:"
  echo
  printf '    snap_vcenter_datacenter: "%s"\n' "$@"
}

#######################################
# The servers in an inventory (every group), one per line:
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
        | ([to_entries[] | select(.key != "_meta") | (.value.hosts // [])[]]
           | reduce .[] as $x ([]; if any(.[]; . == $x) or $x == "localhost" then . else . + [$x] end))[]
        | . as $h | ($all._meta.hostvars[$h] // {}) as $v
        | [$h,
           # ip= (or ansible_host= written on the line itself; the one
           # from settings.yml is only a "{{ ... }}" formula here)
           ($v.ip // (($v.ansible_host // "") as $a
              | if $a == "" or ($a | contains("{{")) then null else $a end)
            // $h),
           ($v.ansible_user // $me),
           ($v.vm_name // (if ($h | test("^[0-9.]+$")) then $h else ($h | split(".")[0]) end))]
        | @tsv'
}

#######################################
# The value of one setting for the servers (inventory or
# settings/settings.yml), as the first server sees it - or, with no servers
# listed yet, as settings/settings.yml says; the default if not set.
# Arguments:
#   The setting, and optional: the default (if it is not set). The servers
#   are the ones in ${inventory} (the script's -i), else input/inventory.ini.
#######################################
procedure_setting() {
  local value
  local list="${inventory:-${PROCEDURE_ANSIBLE%/ansible}/input/inventory.ini}"
  # No servers listed yet (setup steps 1 to 3): read settings.yml through a
  # stand-in server, so the settings still count.
  [[ -n "$(procedure_servers "${list}")" ]] || list="settings-only,"
  value="$(LC_ALL=C.UTF-8 ansible-inventory -i "${list}" --playbook-dir "${PROCEDURE_ANSIBLE}" --list 2>/dev/null \
    | jq -r --arg k "$1" '
        ([to_entries[] | select(.key != "_meta") | (.value.hosts // [])[]]
           | reduce .[] as $x ([]; if any(.[]; . == $x) or $x == "localhost" then . else . + [$x] end))[0] as $h
        | if $h then (._meta.hostvars[$h][$k] // empty) else empty end
        | if type == "string" then . else tojson end')"
  printf '%s' "${value:-${2:-}}"
}
