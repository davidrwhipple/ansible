#!/bin/bash
#
# 4b2-system.sh - step 4b, check 2: does each server run a supported system,
# and is it not this machine?
#
# Supported: RHEL 8, 9, 10 (and Rocky, AlmaLinux, Oracle Linux,
# CentOS Stream 8/9/10), Ubuntu 20, 22, 24, 26. This machine is never
# patched by itself (it cannot reboot itself in the middle of a run).
# Run by 4b-check-servers.sh; you can also run it alone:
#   checks/4b2-system.sh [-i INVENTORY]

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
check_options "$@"

# A marker file on this machine, for this check only: a server that has it
# IS this machine. (Names, IP addresses and machine-id cannot prove that:
# cloned VMs and shared virtual addresses look alike.)
marker="$(mktemp /tmp/.snap-patch-reboot-validate-XXXXXXXX)" \
  || { miss "marker file" "cannot create one in /tmp"; exit 1; }
chmod 644 "${marker}"
trap 'rm -f "${marker}"' EXIT
echo "System on each server"
read_servers
for line in "${servers[@]}"; do
  IFS=$'\t' read -r name address user _ <<<"${line}"
  if ! out="$(on_server "${user}@${address}" \
       "test -e '${marker}' && echo SAME || echo other"'; . /etc/os-release; echo "$ID|${VERSION_ID%%.*}|$PRETTY_NAME"' 2>&1)"; then
    fail "${name}" "could not check: $(tail -1 <<<"${out}")"
    info "first make the SSH login work:  ./2-test-ssh.sh"
    continue
  fi
  IFS='|' read -r id major pretty <<<"$(tail -1 <<<"${out}")"
  if [[ "$(head -1 <<<"${out}")" == SAME ]]; then
    fail "${name}" "this IS the machine you run the tool on -" \
      "remove it from the inventory"
    continue
  fi
  case "${id}:${major}" in
    rhel:8|rhel:9|rhel:10|rocky:8|rocky:9|rocky:10 \
      |almalinux:8|almalinux:9|almalinux:10|ol:8|ol:9|ol:10 \
      |centos:8|centos:9|centos:10|ubuntu:20|ubuntu:22|ubuntu:24|ubuntu:26)
      ok "${name}" "${pretty}"
      ;;
    *)
      fail "${name}" "${pretty:-unknown system} is not supported"
      ;;
  esac
done
check_done
