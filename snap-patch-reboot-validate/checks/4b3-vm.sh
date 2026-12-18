#!/bin/bash
#
# 4b3-vm.sh - step 4b, check 3: can each server's VM be found in vCenter?
#
# It looks for a VM named like the server (or vm_name= from the inventory).
# If there is none, that server FAILS: it shows what it found instead (e.g.
# the same name in other upper/lower case) and the whole line to put in the
# inventory instead.
# Run by 4b-check-servers.sh; you can also run it alone:
#   checks/4b3-vm.sh [-i INVENTORY]

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
check_options "$@"

echo "Each server's VM in vCenter"
read_servers
for line in "${servers[@]}"; do
  IFS=$'\t' read -r name address _ vm <<<"${line}"
  # The server's IP addresses help find a VM with another name.
  ips=()
  if [[ "${address}" =~ ^[0-9.]+$ ]]; then
    ips=("${address}")
  else
    mapfile -t ips < <(getent ahostsv4 "${address}" 2>/dev/null \
      | awk '{print $1}' | sort -u)
  fi
  if ! out="$(vc findvm "${vm}" "${name}" "${ips[@]}" 2>&1)"; then
    vc_trouble "${name}" "${out}"
    continue
  fi
  if [[ "$(jq -r .exact <<<"${out}")" == true ]]; then
    ok "${name}" "VM ${vm}"
    continue
  fi
  mapfile -t found < <(jq -r '.candidates[] | "\(.name) (\(.how))"' <<<"${out}")
  if (( ${#found[@]} == 0 )); then
    fail "${name}" "no VM named ${vm}, and no VM with its address"
    info "find its VM name in vCenter, then add to its line in the inventory:"
    info "  vm_name=<the VM name>"
  else
    # Not good enough to patch: the list must name the VM exactly.
    fail "${name}" "no VM named ${vm}; found: ${found[*]}"
    info "if that is it, change its line in ${inventory#"${TOOL_FOLDER}"/} to:"
    # Not indented like the other lines, so it is easy to copy whole.
    echo
    echo "      $(line_with_vm_name "${name}" \
      "$(jq -r '.candidates[0].name' <<<"${out}")")"
    echo
  fi
done
check_done
