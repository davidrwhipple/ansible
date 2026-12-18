#!/bin/bash
#
# inventory-line.sh - a server's line in the inventory, with vm_name= set to
# a VM name: the whole line, ready to copy in place of the old one.
#
# Usage: inventory-line.sh INVENTORY SERVER VM_NAME
# Used by checks/4b3-vm.sh (step 4b) and steps 4c / 4d.

set -uo pipefail
inventory="$1"
server="$2"
vm_value="$3"

# The server's own line: its first word is the name (notes left out).
line="$(awk -v n="${server}" '$1 == n && $1 !~ /^[#;]/ { print; exit }' \
  "${inventory}" 2>/dev/null)"
[[ -n "${line}" ]] || line="${server}"
# Drop an old vm_name=..., then add the new one.
line="$(sed -E 's/[[:space:]]+vm_name=("[^"]*"|'"'"'[^'"'"']*'"'"'|[^[:space:]]*)//' \
  <<<"${line}" | sed -E 's/[[:space:]]+$//')"
[[ "${vm_value}" == *[[:space:]]* ]] && vm_value="\"${vm_value}\""
echo "${line}  vm_name=${vm_value}"
