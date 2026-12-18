#!/bin/bash
#
# 4b1-sudo.sh - step 4b, check 1: may your user on each server use sudo?
# (Installing updates and rebooting need root.)
#
# Run by 4b-check-servers.sh; you can also run it alone:
#   checks/4b1-sudo.sh [-i INVENTORY]

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
check_options "$@"

echo "sudo on each server (needed to install updates and reboot)"
read_servers
for line in "${servers[@]}"; do
  IFS=$'\t' read -r name address user _ <<<"${line}"
  if out="$(on_server "${user}@${address}" sudo -n true 2>&1)"; then
    ok "${name}" "sudo works, no password needed"
  elif grep -qiE "password is required|a terminal is required" <<<"${out}"; then
    ok "${name}" "sudo works with your password"
    info "steps 4c and 4d ask for it once at the start"
  elif grep -qiE "not in the sudoers|not allowed|may not run sudo" <<<"${out}"; then
    fail "${name}" "${user} may NOT use sudo there - ask the server's admin"
  else
    fail "${name}" "could not check: $(tail -1 <<<"${out}")"
    info "first make the SSH login work:  ./2-test-ssh.sh"
  fi
done
check_done
