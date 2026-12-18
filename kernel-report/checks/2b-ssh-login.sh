#!/bin/bash
#
# 2b-ssh-login.sh - step 2, check b: does every server let you in with
# your SSH key (no password)?
#
# With --fix, for each server that does not yet, it offers to copy your key
# there (ssh-copy-id: asks that server's password once, and the first time
# asks you to accept the server's "host key": type  yes).
#
# Run by 2-test-ssh.sh (with --fix), and in snap-patch-reboot-validate also by
# 4b-check-servers.sh; you can also run it alone:
#   checks/2b-ssh-login.sh [--fix] [-i INVENTORY]

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
fix=false
CHECK_OPTIONS="--fix=fix"
check_options "$@"

key=""
for candidate in ~/.ssh/id_ed25519 ~/.ssh/id_ecdsa ~/.ssh/id_rsa; do
  [[ -r "${candidate}.pub" ]] && { key="${candidate}.pub"; break; }
done

echo "SSH login to each server (with your key, no password)"
read_servers
for line in "${servers[@]}"; do
  IFS=$'\t' read -r name address user _ <<<"${line}"
  if error="$(on_server "${user}@${address}" true 2>&1 >/dev/null)"; then
    ok "${name}" "works (${user}@${address})"
    continue
  fi
  if grep -q "IDENTIFICATION HAS CHANGED" <<<"${error}"; then
    # Never "fixed" here: it can mean a different machine is answering.
    fail "${name}" "STOP: this server's identity (host key) has CHANGED."
    info "Ask its admin if it was rebuilt. Only if they say yes, type:"
    info "  ssh-keygen -R ${address}     then run this step again."
    continue
  fi
  if grep -qiE "timed out|no route|could not resolve|refused|unreachable" \
       <<<"${error}"; then
    fail "${name}" "cannot reach ${address}: $(tail -1 <<<"${error}")"
    if grep -qi "could not resolve" <<<"${error}"; then
      info "This machine does not know that name. Check the spelling in the"
      info "inventory; if the name is right but not in DNS, add its address"
      info "on the same line:   ${name}  ip=192.168.1.20   (its real address)"
    else
      info "Is the name or address in the inventory right? Is the server on?"
    fi
    continue
  fi
  if [[ "${fix}" == true && -n "${key}" ]]; then
    warn "${name}" "your key is not on this server yet"
    if procedure_yesno "           Copy your key to ${user}@${address} now (it asks that server's password)?"
    then
      ssh-copy-id -i "${key}" "${user}@${address}"
      if on_server "${user}@${address}" true >/dev/null 2>&1; then
        ok "${name}" "works now"
        warnings=$(( warnings - 1 ))
        continue
      fi
    fi
    fail "${name}" "still cannot log in with your key"
  else
    fail "${name}" "your key is not on this server yet - run:  ./2-test-ssh.sh"
  fi
done
check_done
