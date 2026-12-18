#!/bin/bash
#
# tool-checks.sh - snap-patch-reboot-validate's own checks helpers: vCenter
# (read by lib/checks-lib.sh, which is the same file in all three tools).

# shellcheck disable=SC2034  # some values are used by the checks only
readonly GOVC="${SNAP_GOVC_PROGRAM:-${HOME}/bin/govc}"
readonly GOVC_ENV="${SNAP_VCENTER_LOGIN_FILE:-${HOME}/.config/vcenter/govc.env}"
readonly CA_FILE="${SNAP_VCENTER_CERTIFICATE_FILE:-${HOME}/.config/vcenter/vcsa-ca.pem}"
readonly MIN_GOVC=0.30         # oldest govc that works
readonly GOVC_DOWNLOADS="https://github.com/vmware/govmomi/releases"

#######################################
# Reports a vCenter error for a server. A datacenter message (vCenter has
# several and none is set, or the one set is not in vCenter) is shown whole,
# once: it holds the lines to copy into settings/settings.yml.
# Arguments:
#   The server's name, then vc.sh's output.
#######################################
vc_trouble() {
  if grep -q 'snap_vcenter_datacenter: "' <<<"$2"; then
    if [[ "${datacenter_shown:-}" == true ]]; then
      fail "$1" "the vCenter datacenter is not set right - see above"
      return
    fi
    fail "$1" "the vCenter datacenter is not set right - see below"
    sed 's/^vc\.sh: //; s/^/  /; s/^ *$//' <<<"$2"
    echo
    datacenter_shown=true
    return
  fi
  fail "$1" "vCenter did not answer: $(tail -1 <<<"$2")"
  info "check the vCenter login:  ./4a-setup-vcenter.sh"
}

#######################################
# A server's line in the inventory, with vm_name= set to a VM name: the
# whole line, ready to copy in place of the old one.
# Arguments:
#   The server's name (as in the inventory), then the VM name.
# Outputs:
#   The new line.
#######################################
line_with_vm_name() {
  "${TOOL_FOLDER}/lib/inventory-line.sh" "${inventory}" "$1" "$2"
}

#######################################
# Runs lib/vc.sh (vCenter) with the datacenter set for the servers
# (snap_vcenter_datacenter; "" = the only one).
# Arguments:
#   vc.sh's command and arguments.
#######################################
vc() {
  if [[ -z "${vc_datacenter+set}" ]]; then
    vc_datacenter=""
    [[ -r "${inventory}" ]] \
      && vc_datacenter="$(procedure_setting snap_vcenter_datacenter "")"
  fi
  GOVC_DATACENTER="${vc_datacenter}" "${TOOL_FOLDER}/lib/vc.sh" "$@"
}
