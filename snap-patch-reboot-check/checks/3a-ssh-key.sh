#!/bin/bash
#
# 3a-ssh-key.sh - step 3, check a: do you have an SSH key on this machine?
# (The tool logs in to the servers with it, never with a password.)
#
# Run by 3-test-ssh.sh (which can make one) and before every run; you can
# also run it alone:  checks/3a-ssh-key.sh

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
check_options "$@"

echo "SSH key"
found=""
for key in ~/.ssh/id_ed25519 ~/.ssh/id_ecdsa ~/.ssh/id_rsa; do
  if [[ -r "${key}" && -r "${key}.pub" ]]; then
    found="${key}"
    break
  fi
done
if [[ -n "${found}" ]]; then
  ok "SSH key" "${found}"
else
  miss "SSH key" "none yet - run:  ./3-test-ssh.sh"
fi
check_done
