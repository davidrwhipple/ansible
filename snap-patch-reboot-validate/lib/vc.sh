#!/bin/bash
#
# vc.sh - small govc wrapper used by ansible/snap-patch-reboot-validate.yml and checks/.
# Runs on the Ansible host. The vCenter credentials are read here from the
# govc env file (GOVC_URL, GOVC_USERNAME, GOVC_PASSWORD), so they never pass
# through Ansible variables, the command line, or the logs.
#
# Snapshots made by this tool are named
# "snap-patch-reboot-validate-YYYYMMDD-HHMMSS-xxxx" (date, time, random hex) and
# their description starts with "snap-patch-reboot-validate ". This script only
# ever CREATES snapshots and reads them.
#
# Usage (every answer is JSON, except snapshot):
#   vc.sh about                  vCenter name, version and datacenter (also a
#                                login test)
#   vc.sh vminfo VM              VM summary with its snapshots
#                                ({"found": false} if there is no such VM)
#   vc.sh findvm NAME FQDN [IP...]
#                                look for the server's VM:
#                                {"exact": true/false,
#                                 "candidates": [{"name": .., "how": ..}]}
#                                exact = a VM is named exactly NAME
#   vc.sh vmnames                every VM name in the datacenter, as a list
#   vc.sh dsfree DATASTORE       {"free_gb": .., "capacity_gb": ..}
#   vc.sh access VM_ID           what this vCenter login can see and do:
#                                {"user", "hosts", "vms", "roles",
#                                 "can_snapshot"} (VM_ID = vminfo's moid)
#   vc.sh snapshot VM NAME DESC QUIESCE
#                                create a snapshot without memory
#                                (QUIESCE = true or false)
#
# Environment (set by the playbook):
#   GOVC_DATACENTER                 datacenter path, e.g. "/DC1"; empty =
#                                   auto-detect (only with one datacenter)
#   SNAP_GOVC_PROGRAM              govc program
#                                   (default ~/bin/govc)
#   SNAP_VCENTER_LOGIN_FILE        credentials file, mode 600
#                                   (default ~/.config/vcenter/govc.env)
#   SNAP_VCENTER_CERTIFICATE_FILE  vCenter CA certificate
#                                   (default ~/.config/vcenter/vcsa-ca.pem)

set -uo pipefail
export LC_ALL=C

readonly GOVC="${SNAP_GOVC_PROGRAM:-${HOME}/bin/govc}"
readonly CONFIG_FOLDER="${HOME}/.config/vcenter"
# procedure_datacenter_lines: the datacenter message, shared with step 4a
# shellcheck source=lib/procedure.sh
. "$(dirname "${BASH_SOURCE[0]}")/procedure.sh"
readonly LOGIN_FILE="${SNAP_VCENTER_LOGIN_FILE:-${CONFIG_FOLDER}/govc.env}"
readonly CA_FILE="${SNAP_VCENTER_CERTIFICATE_FILE:-\
${CONFIG_FOLDER}/vcsa-ca.pem}"
# snap-patch-reboot-validate-YYYYMMDD-HHMMSS-xxxx (xxxx random hex). Older runs
# named them prepatch-...; those are only read, never created.
readonly SNAPSHOT_NAME_RE='^snap-patch-reboot-validate-[0-9]{8}-[0-9]{6}-[0-9a-f]{4}$'
readonly SNAPSHOT_DESCRIPTION_START='snap-patch-reboot-validate '
readonly TRIES=3          # vCenter requests are tried this many times,
readonly TRY_PAUSE=10     # this many seconds apart

# jq: a VM's snapshots as a flat list, with their age in days.
# The $ names are jq's own, so the single quotes are meant.
# shellcheck disable=SC2016
readonly SNAPSHOTS_JQ='
  def age: (sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601)
           as $t | ((now - $t) / 86400 * 10 | floor / 10);
  [ (.snapshot.rootSnapshotList // [])[] | recurse(.childSnapshotList[]?)
    | {name, moid: .snapshot.value, description: (.description // ""),
       created: .createTime, age_days: (.createTime | age),
       quiesced: (.quiesced // false)} ]'

# jq: the VM summary printed by "vminfo".
# shellcheck disable=SC2016
readonly VM_SUMMARY_JQ='
  [.config.hardware.device[]
   | select(.backing.fileName? and (.deviceInfo.label | test("^Hard disk")))]
  as $disks
  | {found: true, name: .name, moid: .self.value,
     power: .runtime.powerState, host: $host,
     consolidation_needed: (.runtime.consolidationNeeded // false),
     committed_gb: (.summary.storage.committed / 1073741824 | ceil),
     guest_os: (.config.guestFullName // ""),
     tools: (.guest.toolsRunningStatus // ""),
     guest_hostname: (.guest.hostName // ""),
     guest_ips: [.guest.net[]?.ipAddress[]? | select(test("^[0-9.]+$"))],
     disks: [$disks[] | .backing.fileName],
     datastores: ([$disks[] | .backing.fileName
                   | capture("^\\[(?<ds>[^\\]]+)\\]").ds] | unique),
     independent_disks: [$disks[]
                         | select((.backing.diskMode // "")
                                  | test("^independent"))
                         | .backing.fileName],
     current_snapshot: (.snapshot.currentSnapshot.value // ""),
     snapshots: $snaps, busy_task: $busy}'

#######################################
# Prints an error to STDERR and exits 1.
# Arguments:
#   The message.
#######################################
die() {
  echo "vc.sh: $*" >&2
  exit 1
}

#######################################
# Runs govc with the given arguments.
#######################################
g() {
  "${GOVC}" "$@"
}

#######################################
# Checks the tools, loads the vCenter login and picks the datacenter.
# Globals:
#   GOVC_* (exported for govc), DATACENTER (set)
#######################################
connect() {
  local mode
  local try
  local datacenters=()

  command -v jq >/dev/null || die "jq is not installed"
  [[ -x "${GOVC}" ]] || die "govc not found at ${GOVC}"
  [[ -r "${LOGIN_FILE}" ]] \
    || die "missing credentials file ${LOGIN_FILE} - run 4a-setup-vcenter.sh"
  mode="$(stat -c %a "${LOGIN_FILE}")"
  [[ "${mode}" == 600 || "${mode}" == 400 ]] \
    || die "${LOGIN_FILE} must be mode 600 (is ${mode})"
  set -a
  # shellcheck source=/dev/null
  . "${LOGIN_FILE}"
  set +a
  if [[ -r "${CA_FILE}" ]]; then
    export GOVC_TLS_CA_CERTS="${CA_FILE}"
  fi
  export GOVC_PERSIST_SESSION=false

  if [[ -n "${GOVC_DATACENTER-}" ]]; then
    # Chosen in settings/settings.yml: it must be one of vCenter's.
    mapfile -t datacenters < <(g find / -type d 2>/dev/null)
    if (( ${#datacenters[@]} > 0 )) \
       && ! printf '%s\n' "${datacenters[@]#/}" | grep -qxF "${GOVC_DATACENTER#/}"; then
      {
        echo "vc.sh: The settings say  snap_vcenter_datacenter: \"${GOVC_DATACENTER#/}\""
        echo "but vCenter has no datacenter by that name."
        procedure_datacenter_lines "${datacenters[@]#/}"
      } >&2
      exit 1
    fi
  fi
  if [[ -z "${GOVC_DATACENTER-}" ]]; then
    # Auto-detect: only possible when vCenter has exactly one datacenter.
    # Asked up to 3 times: a short vCenter hiccup is not "no datacenter".
    for (( try = 1; try <= TRIES; try++ )); do
      mapfile -t datacenters < <(g find / -type d 2>/dev/null)
      (( ${#datacenters[@]} > 0 )) && break
      (( try < TRIES )) && sleep "${TRY_PAUSE}"
    done
    if (( ${#datacenters[@]} > 1 )); then
      # Names without govc's leading "/", and the line to copy.
      {
        echo "vc.sh: vCenter has ${#datacenters[@]} datacenters, and the tool cannot pick one."
        procedure_datacenter_lines "${datacenters[@]#/}"
      } >&2
      exit 1
    fi
    (( ${#datacenters[@]} == 1 )) \
      || die "this vCenter login sees no datacenter - check its rights"
    export GOVC_DATACENTER="${datacenters[0]}"
  fi
  DATACENTER="${GOVC_DATACENTER}"
}

#######################################
# The VM's full details as one line of JSON; nothing if the VM does not
# exist (for govc that is not an error: it prints "virtualMachines": null).
# Any govc error (vCenter busy, network blip, login expired) is retried, then
# the script stops with govc's own message, so a short vCenter hiccup is
# never mistaken for "VM not found".
# Arguments:
#   The VM name.
# Outputs:
#   JSON to STDOUT.
#######################################
vm_json() {
  local out
  local errors
  local message
  local try
  errors="$(mktemp)"
  for (( try = 1; try <= TRIES; try++ )); do
    if out="$(g vm.info -json -r "$1" 2>"${errors}")"; then
      rm -f "${errors}"
      jq -c '(.virtualMachines // .VirtualMachines // [])[0] // empty' \
        <<<"${out}"
      return 0
    fi
    (( try < TRIES )) && sleep "${TRY_PAUSE}"
  done
  message="$(tr '\n' ' ' <"${errors}")"
  rm -f "${errors}"
  die "vCenter did not answer for VM '$1' (tried ${TRIES} times):" \
      "${message:-no message}"
}

#######################################
# Finds the first queued or running vCenter task on a VM.
# Arguments:
#   The VM's JSON (from vm_json).
# Outputs:
#   The task's descriptionId to STDOUT.
# Returns:
#   0 if the VM is busy, 1 if not.
#######################################
vm_busy() {
  local task
  local state
  for task in $(jq -r '.recentTask[]? | "Task:\(.value)"' <<<"$1"); do
    state="$(g object.collect -s "${task}" info.state 2>/dev/null)"
    if [[ "${state}" == running || "${state}" == queued ]]; then
      g object.collect -s "${task}" info.descriptionId 2>/dev/null \
        || echo task
      return 0
    fi
  done
  return 1
}

#######################################
# vc.sh about: vCenter name, version and the datacenter in use.
#######################################
cmd_about() {
  local host="${GOVC_URL#*://}"   # no https://
  host="${host##*@}"              # no user:password@
  host="${host%%/*}"              # no /sdk
  g about -json \
    | jq -c --arg dc "${DATACENTER}" --arg url "https://${host}/ui/" \
      '(.about // .About) | {name: .fullName, version: .version,
         build: .build, api: .apiVersion, datacenter: $dc, login_url: $url}'
}

#######################################
# vc.sh vminfo VM: the VM summary, with its snapshots.
#######################################
cmd_vminfo() {
  local vm="${1:-}"
  local vm_details
  local host
  local busy
  local snapshots
  [[ -n "${vm}" ]] || die "vminfo needs a VM name"
  # A vCenter error stops here (the message is already printed).
  vm_details="$(vm_json "${vm}")" || exit 1
  if [[ -z "${vm_details}" ]]; then
    jq -nc --arg n "${vm}" '{found: false, name: $n}'
    return 0
  fi
  host="$(g object.collect -s \
    "HostSystem:$(jq -r .runtime.host.value <<<"${vm_details}")" name \
    2>/dev/null)"
  busy="$(vm_busy "${vm_details}")" || busy=""
  snapshots="$(jq -c "${SNAPSHOTS_JQ}" <<<"${vm_details}")"
  jq -c --arg host "${host}" --arg busy "${busy}" \
    --argjson snaps "${snapshots}" "${VM_SUMMARY_JQ}" <<<"${vm_details}"
}

#######################################
# Every VM name in the datacenter (just the last part of each path:
# /DC/vm/folder/app01 -> app01). Tried 3 times: vCenter sometimes fails a
# request for a moment.
# Outputs:
#   One name per line to STDOUT.
#######################################
all_vm_names() {
  local list=""
  local try
  for (( try = 1; try <= TRIES; try++ )); do
    if list="$(g find / -type m 2>&1)" && [[ -n "${list}" ]]; then
      printf '%s\n' "${list}" | sed 's|.*/||'
      return 0
    fi
    (( try < TRIES )) && sleep "${TRY_PAUSE}"
  done
  die "could not list the VMs in vCenter: ${list:-no VMs returned}"
}

#######################################
# vc.sh findvm NAME FQDN [IP...]: look for the server's VM, in this order:
#   1. a VM named exactly NAME (the inventory short name, or vm_name=)
#   2. a VM named exactly the full name (FQDN)
#   3. a VM with either name in different upper/lower case (app01 = APP01)
#   4. a VM whose VMware Tools report one of the server's IP addresses
#   5. a VM whose VMware Tools report the server's hostname
# Prints what was found and how; the playbook decides (or asks) which to use.
#######################################
cmd_findvm() {
  local name="${1:-}"
  local fqdn="${2:-}"
  local found=()          # lines of "VM name<TAB>how it was found"
  local all=()
  local exact=false
  local names
  local vm
  local ip
  local path
  local line
  [[ -n "${name}" ]] || die "findvm needs a name"
  shift 2 || shift $#

  # all_vm_names runs in its own process: a failure there must stop us too.
  names="$(all_vm_names)" || exit 1
  mapfile -t all <<<"${names}"
  for vm in "${all[@]}"; do
    if [[ "${vm}" == "${name}" ]]; then
      exact=true
      found+=("${vm}"$'\t'"same name as the inventory")
    elif [[ -n "${fqdn}" && "${vm}" == "${fqdn}" ]]; then
      found+=("${vm}"$'\t'"the full name (FQDN)")
    # ${vm,,} = vm in lower case
    elif [[ "${vm,,}" == "${name,,}" \
            || ( -n "${fqdn}" && "${vm,,}" == "${fqdn,,}" ) ]]; then
      found+=("${vm}"$'\t'"same name, different upper/lower case")
    fi
  done
  for ip in "$@"; do                    # VMware Tools: the VM's IP address
    while read -r path; do
      [[ -n "${path}" ]] && found+=("${path##*/}"$'\t'"its IP address ${ip}")
    done < <(g find / -type m -guest.ipAddress "${ip}" 2>/dev/null)
  done
  while read -r path; do                # VMware Tools: the VM's hostname
    [[ -n "${path}" ]] \
      && found+=("${path##*/}"$'\t'"its hostname (VMware Tools)")
  done < <(g find / -type m -guest.hostName "${name}" 2>/dev/null
           if [[ -n "${fqdn}" ]]; then
             g find / -type m -guest.hostName "${fqdn}" 2>/dev/null
           fi)

  # Found another way (e.g. by IP) but named exactly like the inventory:
  # that is exact too.
  for line in "${found[@]}"; do
    [[ "${line%%$'\t'*}" == "${name}" ]] && exact=true
  done
  # One entry per VM (the first way it was found wins), as JSON.
  printf '%s\n' "${found[@]}" \
    | awk -F'\t' 'NF == 2 && !seen[$1]++' \
    | jq -R -s -c --argjson exact "${exact}" \
      '{exact: $exact,
        candidates: [split("\n")[] | select(length > 0) | split("\t")
                     | {name: .[0], how: .[1]}]}'
}

#######################################
# vc.sh vmnames: every VM name in the datacenter, as a JSON list.
#######################################
cmd_vmnames() {
  g find / -type m 2>/dev/null \
    | sed 's|.*/||' \
    | jq -R -s -c '[split("\n")[] | select(length > 0)]'
}

#######################################
# vc.sh dsfree DATASTORE: free space and size, in GB.
#######################################
cmd_dsfree() {
  local datastore="${1:-}"
  [[ -n "${datastore}" ]] || die "dsfree needs a datastore"
  g datastore.info -json "${datastore}" \
    | jq -c '(.datastores // .Datastores)[0].summary
             | {free_gb: (.freeSpace / 1073741824 | floor),
                capacity_gb: (.capacity / 1073741824 | floor)}'
}

#######################################
# vc.sh access VM_ID: checks this vCenter login. It must see the ESXi hosts
# and VMs, and on this VM it must hold VirtualMachine.State.CreateSnapshot.
# An object's effectiveRole holds the roles this session really has there
# (groups and inherited permissions included); role.ls gives each role's
# privileges.
# Arguments:
#   The VM's managed object id (moid from vminfo, e.g. vm-1234).
# Outputs:
#   JSON to STDOUT.
#######################################
cmd_access() {
  local vm="${1:-}"
  local user
  local hosts
  local vms
  local out
  local role_list
  [[ -n "${vm}" ]] || die "access needs a VM id"
  user="$(g object.collect -s SessionManager:SessionManager \
            currentSession.userName 2>/dev/null)" || user=""
  hosts="$(g find / -type h 2>/dev/null | grep -c .)" || hosts=0
  vms="$(g find / -type m 2>/dev/null | grep -c .)" || vms=0
  role_list="$(g role.ls -json 2>&1)" \
    || die "could not list the vCenter roles: $(head -c 300 <<<"${role_list}")"
  # govc prints its fault as JSON on STDOUT, so read it before using it
  out="$(g object.collect -json "VirtualMachine:${vm}" effectiveRole 2>&1)" \
    || die "could not read this login's role on VM ${vm}:" \
           "$(jq -r '.Fault.String? // empty' <<<"${out}" 2>/dev/null \
              || head -c 300 <<<"${out}")"
  jq -c --arg user "${user:-${GOVC_USERNAME:-}}" --argjson hosts "${hosts}" \
    --argjson vms "${vms}" --argjson vm "${out}" '
    . as $all
    | def privileges($ids):
        [$all[] | select(.roleId as $i | $ids | index($i)) | .privilege[]?];
      def names($ids):
        [$all[] | select(.roleId as $i | $ids | index($i)) | .name];
      ([$vm[] | select(.name == "effectiveRole") | .val._value[]?]) as $roles
    | {user: $user, hosts: $hosts, vms: $vms, roles: names($roles),
       can_snapshot: (privileges($roles)
                      | index("VirtualMachine.State.CreateSnapshot") != null)}' \
    <<<"${role_list}"
}

#######################################
# vc.sh snapshot VM NAME DESC QUIESCE: create a snapshot (no memory).
#######################################
cmd_snapshot() {
  local vm
  local name
  local description
  local quiesce
  local started="${SECONDS}"
  (( $# == 4 )) || die "snapshot needs VM NAME DESC QUIESCE"
  vm="$1"
  name="$2"
  description="$3"
  quiesce="$4"
  [[ "${name}" =~ ${SNAPSHOT_NAME_RE} ]] \
    || die "snapshot name must look like" \
           "snap-patch-reboot-validate-YYYYMMDD-HHMMSS-xxxx"
  [[ "${description}" == "${SNAPSHOT_DESCRIPTION_START}"* ]] \
    || die "snapshot description must start with" \
           "'${SNAPSHOT_DESCRIPTION_START}'"
  g snapshot.create -vm "${vm}" -m=false -q="${quiesce}" -d "${description}" \
    "${name}" || die "snapshot.create failed"
  echo "snapshot ${name} created on ${vm} in $(( SECONDS - started ))s" \
       "(memory: no, quiesced: ${quiesce})"
}

#######################################
# Connects, then runs the command given.
# Arguments:
#   The command and its arguments (see the file header).
#######################################
main() {
  local command="${1:-}"
  shift || true
  connect
  case "${command}" in
    about)    cmd_about ;;
    vminfo)   cmd_vminfo "$@" ;;
    findvm)   cmd_findvm "$@" ;;
    vmnames)  cmd_vmnames ;;
    dsfree)   cmd_dsfree "$@" ;;
    access)   cmd_access "$@" ;;
    snapshot) cmd_snapshot "$@" ;;
    *)        die "unknown command '${command}' (see header of $0)" ;;
  esac
}

main "$@"
