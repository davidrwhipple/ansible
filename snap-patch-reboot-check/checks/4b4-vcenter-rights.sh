#!/bin/bash
#
# 4b4-vcenter-rights.sh - step 4b, check 4: may the vCenter login snapshot
# each server's VM? (Create snapshot, on the VM. The same check runs again
# in every run: run step b.)
#
# Run by 4b-check-servers.sh; you can also run it alone:
#   checks/4b4-vcenter-rights.sh [-i INVENTORY]

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
check_options "$@"

echo "vCenter rights on each server's VM (may it be snapshotted?)"
read_servers
for line in "${servers[@]}"; do
  IFS=$'\t' read -r name _ _ vm <<<"${line}"
  if ! info_json="$(vc vminfo "${vm}" 2>&1)"; then
    vc_trouble "${name}" "${info_json}"
    continue
  fi
  if [[ "$(jq -r .found <<<"${info_json}")" != true ]]; then
    warn "${name}" "skipped: no VM named ${vm} (see the check above)"
    continue
  fi
  if ! access="$(vc access "$(jq -r .moid <<<"${info_json}")" 2>&1)"; then
    vc_trouble "${name}" "${access}"
    continue
  fi
  user="$(jq -r .user <<<"${access}")"
  if [[ "$(jq -r .can_snapshot <<<"${access}")" != true ]]; then
    fail "${name}" "${user} may NOT snapshot VM ${vm}"
    info "ask your VMware team for: Virtual machine > Snapshot management >"
    info "Create snapshot, on this VM"
  else
    ok "${name}" "may snapshot VM ${vm}"
  fi
done
check_done
