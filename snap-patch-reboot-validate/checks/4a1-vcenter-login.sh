#!/bin/bash
#
# 4a1-vcenter-login.sh - step 4a, check 1: is the vCenter login saved, and
# does it work?
#
# Run by 4a-setup-vcenter.sh and before every run; you can also run it
# alone:  checks/4a1-vcenter-login.sh

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
check_options "$@"

echo "vCenter login"
login_file_ok=false
if [[ -r "${GOVC_ENV}" ]]; then
  mode="$(stat -c %a "${GOVC_ENV}")"
  settings="$(grep -oE '^(GOVC_URL|GOVC_USERNAME|GOVC_PASSWORD)=' \
    "${GOVC_ENV}" | sort -u | wc -l)"
  if [[ "${mode}" != 600 && "${mode}" != 400 ]]; then
    miss "vCenter login" "${GOVC_ENV} can be read by others. Fix:" \
      " chmod 600 ${GOVC_ENV}"
  elif (( settings < 3 )); then
    miss "vCenter login" "not complete - run:  ./4a-setup-vcenter.sh"
  else
    ok "vCenter login saved" "${GOVC_ENV}"
    login_file_ok=true
  fi
else
  miss "vCenter login" "not set up yet - run:  ./4a-setup-vcenter.sh"
fi
if [[ -r "${GOVC_ENV}" ]] && grep -q '^GOVC_INSECURE=1' "${GOVC_ENV}"; then
  warn "vCenter certificate" "NOT checked (set up with --insecure; test" \
    "lab only). To check it:  ./4a-setup-vcenter.sh"
elif [[ -r "${CA_FILE}" ]]; then
  ok "vCenter certificate" "${CA_FILE}"
else
  warn "vCenter certificate" "not saved - run:  ./4a-setup-vcenter.sh"
fi
# Really log in, if everything needed is here.
if [[ "${login_file_ok}" == true && -x "${GOVC}" ]] \
   && command -v jq >/dev/null; then
  if out="$(vc about 2>&1)"; then
    ok "vCenter connection" "$(jq -r \
      '.name + " - datacenter " + (.datacenter | sub("^/"; ""))' \
      <<<"${out}" 2>/dev/null || echo ok)"
  elif grep -q 'snap_vcenter_datacenter: "' <<<"${out}"; then
    # The login works; the datacenter is not set, or not one of vCenter's.
    miss "vCenter datacenter" "not set right (the login works) - see below"
    sed 's/^vc\.sh: //; s/^/  /; s/^ *$//' <<<"${out}"
  else
    miss "vCenter connection" "login failed: $(tail -1 <<<"${out}")"
    info "to set the login again, run:  ./4a-setup-vcenter.sh"
  fi
fi
check_done
