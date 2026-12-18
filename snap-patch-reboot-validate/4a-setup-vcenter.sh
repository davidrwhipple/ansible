#!/bin/bash
#
# 4a-setup-vcenter.sh - PROCEDURE STEP 4a: connect to vCenter.
#
# Sets up the vCenter login for snap-patch-reboot-validate, step by step. Run it
# once per user, on the machine you run the tool on. At the end it checks the
# login with checks/4a1-vcenter-login.sh.
#
# It asks for the vCenter address, username and password, fetches vCenter's
# certificate and shows its fingerprint for you to confirm, logs in once to
# prove it all works, and then saves:
#   ~/.config/vcenter/govc.env      the login (readable by you only, mode 600)
#   ~/.config/vcenter/vcsa-ca.pem   vCenter's certificate (so the connection
#                                   is checked, not just trusted)
# Nothing is saved until the login works. Run it again to change the login
# (e.g. a new password); the old files are kept as *.bak-<date>.
#
# The account needs only: read access to the VMs, hosts and datastores, and
# "Virtual machine > Snapshot management > Create snapshot" on the VMs (see
# usage.txt, VCENTER ACCOUNT).
#
# Usage: 4a-setup-vcenter.sh [--insecure] [-h | --help]
#
#   --insecure   do NOT check vCenter's certificate (for a test lab whose
#                certificate cannot be checked). The login then goes to
#                whatever answers at that address. It asks you first, and
#                every check before a run warns about it. To turn the check
#                back on: run this step again without --insecure.
#
# Environment (optional, the same as the tool uses):
#   SNAP_GOVC_PROGRAM              govc program (default ~/bin/govc)
#   SNAP_VCENTER_LOGIN_FILE        where to save the login
#   SNAP_VCENTER_CERTIFICATE_FILE  where to save the certificate
#
# Exit status: 0 = saved and working, 1 = nothing saved.

set -uo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # this script's folder
readonly HERE
# shellcheck source=lib/procedure.sh
. "${HERE}/lib/procedure.sh"

readonly GOVC="${SNAP_GOVC_PROGRAM:-${HOME}/bin/govc}"
readonly CONFIG_FOLDER="${HOME}/.config/vcenter"
readonly LOGIN_FILE="${SNAP_VCENTER_LOGIN_FILE:-${CONFIG_FOLDER}/govc.env}"
readonly CA_FILE="${SNAP_VCENTER_CERTIFICATE_FILE:-\
${CONFIG_FOLDER}/vcsa-ca.pem}"
readonly TRIES=3          # wrong logins allowed before giving up

# Answers, what the login test found, and the work folder (removed on exit).
address=""
username=""
password=""
datacenters=()
insecure=false       # --insecure: no certificate check
work=""
host=""              # vCenter's name or IP, and its port (from the answers)
port=""

#######################################
# Prints an error to STDERR and exits 1 (nothing has been saved).
# Arguments:
#   The message.
#######################################
die() {
  echo "ERROR: $*" >&2
  echo "Nothing was saved." >&2
  exit 1
}

#######################################
# Removes the work folder (it may hold the password).
#######################################
clean_up() {
  [[ -n "${work}" ]] && rm -rf "${work}"
}

#######################################
# Asks a yes/no question until it gets y, yes, n or no (any case).
# Arguments:
#   The question.
# Returns:
#   0 for yes, 1 for no.
#######################################
yesno() {
  local answer
  while true; do
    read -e -r -p "$1 [y/n]: " answer || return 1
    answer="$(tr -d '[:space:]' <<<"${answer}")"
    case "${answer,,}" in
      y|yes) return 0 ;;
      n|no)  return 1 ;;
      *)     echo "   please answer y, yes, n or no" ;;
    esac
  done
}

#######################################
# Checks the tools this script needs, and that it can ask questions.
#######################################
check_tools() {
  [[ -t 0 ]] || die "run this in a terminal: it asks questions"
  [[ -x "${GOVC}" ]] \
    || die "govc not found at ${GOVC} - run: 1-requirements.sh --install"
  command -v jq >/dev/null \
    || die "jq not found - run: 1-requirements.sh --install"
  command -v openssl >/dev/null \
    || die "openssl not found - install the openssl package"
  command -v curl >/dev/null || die "curl not found - install the curl package"
}

#######################################
# Reads one setting from the current login file, if there is one (used as
# the suggested answer). The file is read in a separate shell.
# Arguments:
#   The setting, e.g. GOVC_URL.
# Outputs:
#   Its value to STDOUT.
#######################################
current_setting() {
  [[ -r "${LOGIN_FILE}" ]] || return 0
  # shellcheck disable=SC1090
  (set -a; . "${LOGIN_FILE}" >/dev/null 2>&1; printf '%s' "${!1:-}")
}

#######################################
# Asks for the address, username and password. The address and username
# start out as the current ones (edit them, or press Enter to keep them);
# an empty password keeps the current one.
#######################################
ask_login() {
  local current_password
  address="$(current_setting GOVC_URL)"
  username="$(current_setting GOVC_USERNAME)"
  current_password="$(current_setting GOVC_PASSWORD)"

  echo
  echo " vCenter login  (edit the line, then press Enter)"
  while true; do
    read -e -r -p "   vCenter address : " -i "${address}" address \
      || die "no answer"
    # "https://vcenter.example.com/sdk" -> "vcenter.example.com"
    # (spaces around it are dropped; spaces inside it are an error)
    address="$(sed -E 's#^[[:space:]]+##; s#[[:space:]]+$##
                       s#^([A-Za-z]+://)*##; s#/.*$##' <<<"${address}")"
    [[ "${address}" =~ ^[A-Za-z0-9.-]+(:[0-9]+)?$ ]] && break
    echo "     please enter the vCenter name, e.g. vcenter.example.com"
  done
  while true; do
    read -e -r -p "   Username        : " -i "${username}" username \
      || die "no answer"
    username="$(tr -d '[:space:]' <<<"${username}")"
    [[ -n "${username}" ]] && break
    echo "     please enter a username, e.g. svc-patch@vsphere.local"
  done
  while true; do
    if [[ -n "${current_password}" ]]; then
      read -r -s -p "   Password        : (Enter = keep the current one) " \
        password || die "no answer"
    else
      read -r -s -p "   Password        : " password || die "no answer"
    fi
    echo
    [[ -z "${password}" ]] && password="${current_password}"
    [[ -n "${password}" ]] && break
    echo "     please enter the password"
  done
}

#######################################
# Does the certificate in a file vouch for the one vCenter shows now?
# (-partial_chain: like govc, any certificate in the file may be the
# anchor.) Prints openssl's reason when it does not.
# Arguments:
#   The certificate file.
# Returns:
#   0 if it does, 1 if not.
#######################################
certificate_matches() {
  local out
  out="$(timeout 30 openssl s_client -connect "${host}:${port}" \
    -servername "${host}" -CAfile "$1" -partial_chain </dev/null 2>/dev/null \
    | grep -m1 'Verify return code')"
  [[ "${out}" == *"code: 0 "* ]] && return 0
  echo "     (does not match: ${out#*code: })"
  return 1
}

#######################################
# Takes the top certificate of the chain vCenter sends into work/ca.pem.
#######################################
certificate_from_connection() {
  timeout 30 openssl s_client -connect "${host}:${port}" -servername "${host}" \
    -showcerts </dev/null 2>/dev/null \
    | awk '/BEGIN CERTIFICATE/ { c = "" } { c = c $0 "\n" }
           /END CERTIFICATE/ { last = c } END { printf "%s", last }' \
    > "${work}/ca.pem"
  grep -q "BEGIN CERTIFICATE" "${work}/ca.pem"
}

#######################################
# Fetches vCenter's root certificate into the work folder (work/ca.pem).
# vCenter publishes it at https://<vCenter>/certs/download.zip (no login
# needed); if that is not there, the top certificate the server sends is
# used instead. Shows what was fetched and asks the user to confirm it.
# Returns:
#   0 if the user confirmed it, 1 if not.
#######################################
fetch_certificate() {
  local server_fingerprint
  host="${address%%:*}"
  port="443"
  [[ "${address}" == *:* ]] && port="${address##*:}"

  echo
  echo " Fetching vCenter's certificate from ${address} ..."
  if curl -s -k -f --max-time 30 -o "${work}/download.zip" \
       "https://${address}/certs/download.zip" \
     && python3 -I -c '
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
names = [n for n in z.namelist()
         if n.startswith("certs/lin/") and n.endswith(".0")]
sys.stdout.write("".join(z.read(n).decode() for n in sorted(names)))
' "${work}/download.zip" > "${work}/ca.pem" 2>/dev/null \
     && grep -q "BEGIN CERTIFICATE" "${work}/ca.pem" \
     && echo "   from https://${address}/certs/download.zip" \
     && certificate_matches "${work}/ca.pem"; then
    :
  else
    # Not there, or vCenter's certificate was signed by another authority
    # (e.g. the company's own): use the top of the chain it sends.
    certificate_from_connection \
      || die "could not reach https://${address} (wrong address," \
             "firewall, or proxy?)"
    echo "   from the connection itself"
    if ! certificate_matches "${work}/ca.pem"; then
      echo "   vCenter's certificate cannot be checked."
      offer_insecure && return 0
      die "vCenter's certificate cannot be checked: ask your VMware" \
          "team for the certificate of the authority that signed it"
    fi
  fi

  # The fingerprint of the certificate the server shows right now: the same
  # one a browser shows (padlock > certificate) for https://<vCenter>.
  server_fingerprint="$(openssl s_client -connect "${host}:${port}" \
    -servername "${host}" </dev/null 2>/dev/null \
    | openssl x509 -noout -fingerprint -sha256 2>/dev/null \
    | sed 's/^.*=//')"
  echo
  echo "   vCenter's certificate authority:"
  openssl x509 -in "${work}/ca.pem" -noout -subject -enddate \
    | sed 's/^subject=/     name      : /; s/^notAfter=/     valid to  : /'
  echo "   ${address} shows the certificate with SHA-256 fingerprint:"
  echo "     ${server_fingerprint:-(could not be read)}"
  echo "   To be sure it is your vCenter, compare that with what your"
  echo "   browser shows for https://${address} (padlock > certificate)."
  echo
  yesno " Is this your vCenter?"
}

#######################################
# Warns what skipping the certificate check means, and asks.
# Globals:
#   insecure (set to true if the answer is yes)
# Returns:
#   0 if the user said yes, 1 if not.
#######################################
offer_insecure() {
  echo
  echo " *** Skip the certificate check? ***"
  echo " Then the login (username and password) goes to whatever answers at"
  echo " ${address:-the vCenter address}, even if it is not your vCenter. Use this only in a"
  echo " test lab. Every check before a run will warn about it. Better, for"
  echo " real servers: ask your VMware team for the certificate of the"
  echo " authority that signed vCenter's."
  echo
  yesno " Skip the certificate check (test lab only)?" || return 1
  insecure=true
}

#######################################
# Runs govc with the login and certificate in the work folder (in its own
# shell, so nothing here changes).
# Arguments:
#   The govc command and its options.
#######################################
govc_new_login() {
  (set -a
   # shellcheck source=/dev/null
   . "${work}/govc.env"
   set +a
   [[ "${insecure}" == true ]] || export GOVC_TLS_CA_CERTS="${work}/ca.pem"
   export GOVC_PERSIST_SESSION=false
   timeout 60 "${GOVC}" "$@")
}

#######################################
# Logs in once with the answers, checking vCenter's certificate. Writes the
# login to work/govc.env first (mode 600): it is copied into place only if
# this works. ("govc about" alone does not log in, so the test lists the
# datacenters, which does.)
# Globals:
#   datacenters (set: the datacenters this login can see)
# Outputs:
#   On success, the vCenter version line to STDOUT; else govc's message.
# Returns:
#   0 if the login worked.
#######################################
test_login() {
  local out
  (umask 077
   printf '%s=%q\n' GOVC_URL "${address}" GOVC_USERNAME "${username}" \
     GOVC_PASSWORD "${password}" > "${work}/govc.env"
   if [[ "${insecure}" == true ]]; then
     echo "# set by 4a-setup-vcenter.sh --insecure: certificate NOT checked"
     echo "GOVC_INSECURE=1"
   fi >> "${work}/govc.env")
  out="$(govc_new_login find / -type d 2>&1)" || {
    echo "${out:-no answer from vCenter within 60 seconds}"
    return 1
  }
  mapfile -t datacenters <<<"${out}"
  [[ -z "${datacenters[0]:-}" ]] && datacenters=()
  govc_new_login about -json 2>/dev/null \
    | jq -r '(.about // .About) | .fullName' 2>/dev/null \
    || echo "logged in"
}

#######################################
# Lists the datacenters this login can see, and says what to do when there
# is more than one (the tool can only pick one by itself).
#######################################
show_datacenters() {
  if (( ${#datacenters[@]} == 1 )); then
    echo "   datacenter: ${datacenters[0]} (found by itself, nothing to set)"
  elif (( ${#datacenters[@]} == 0 )); then
    echo "   WARNING: this account sees no datacenter - check its rights"
    echo "   in vCenter (see usage.txt, VCENTER ACCOUNT)."
  else
    # The one chosen in settings/settings.yml, if any (govc shows each as a
    # path from the top of vCenter, "/DC1"; the name alone works the same).
    local chosen
    chosen="$(inventory="$(procedure_default_inventory)" \
      procedure_setting snap_vcenter_datacenter "")"
    chosen="${chosen#/}"
    if [[ -n "${chosen}" ]] \
       && printf '%s\n' "${datacenters[@]#/}" | grep -qxF "${chosen}"; then
      echo "   datacenter: ${chosen} (chosen in settings/settings.yml;"
      echo "   this vCenter has ${#datacenters[@]})"
      return
    fi
    {
      if [[ -n "${chosen}" ]]; then
        echo "The settings say  snap_vcenter_datacenter: \"${chosen}\""
        echo "but this vCenter has no datacenter by that name."
      fi
      echo "This vCenter has ${#datacenters[@]} datacenters, and the tool cannot pick one."
      procedure_datacenter_lines "${datacenters[@]#/}"
    } | sed 's/^/   /; s/^ *$//'
  fi
}

#######################################
# Copies a file into place (mode 600), keeping the old one as a backup.
# Arguments:
#   The new file, then where it goes.
#######################################
save_file() {
  local backup
  if ! mkdir -p "$(dirname "$2")" || ! chmod 700 "$(dirname "$2")"; then
    die "cannot create $(dirname "$2")"
  fi
  if [[ -e "$2" ]]; then
    backup="$2.bak-$(date +%Y%m%d-%H%M%S)"
    cp -p "$2" "${backup}" || die "cannot back up $2"
    echo "   old one kept as ${backup}"
  fi
  install -m 600 "$1" "$2" || die "cannot write $2"
  echo "   saved ${2}"
}

#######################################
# The whole setup: ask, fetch and confirm the certificate, log in, save.
# Arguments:
#   The command line (see the file header).
#######################################
main() {
  local try
  local logged_in=false
  local version
  case "${1:-}" in
    -h|--help)
      sed -n '2,/^set -uo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    --insecure) insecure=true ;;
    "") ;;
    *) echo "Unknown option: $1 (see --help)" >&2; exit 2 ;;
  esac
  check_tools
  work="$(mktemp -d)" || die "cannot create a temporary folder"
  trap clean_up EXIT

  echo
  procedure_banner 4a "connect to vCenter (4a-setup-vcenter.sh)"
  echo
  echo " snap-patch-reboot-validate - vCenter login setup"
  echo " The login will be saved in ${LOGIN_FILE}"
  if [[ -e "${LOGIN_FILE}" ]]; then
    echo " (it exists already: your answers replace it, once they work)"
  fi

  if [[ "${insecure}" == true ]]; then
    offer_insecure || die "stopped - nothing saved"
  fi
  for (( try = 1; try <= TRIES; try++ )); do
    ask_login
    if [[ "${insecure}" != true ]]; then
      fetch_certificate || die "certificate not confirmed"
    fi
    echo
    echo " Logging in to ${address} as ${username} ..."
    if test_login > "${work}/login.out"; then
      echo "   OK: $(cat "${work}/login.out")"
      logged_in=true
      break
    fi
    version="$(cat "${work}/login.out")"
    echo "   Login failed: $(tail -1 <<<"${version}")"
    if grep -qi 'x509\|certificate' <<<"${version}"; then
      if grep -qi 'unknown authority' <<<"${version}" \
         && [[ -n "${https_proxy:-${HTTPS_PROXY:-}}" ]]; then
        # The certificate checked out above, directly; govc goes through
        # the proxy, which shows its own certificate.
        echo "   (a proxy is set on this machine (https_proxy), and govc"
        echo "   goes through it. vCenter should be reached directly: type"
        echo "     export no_proxy=\"\${no_proxy:+\$no_proxy,}${host}\""
        echo "   then run this step again)"
      elif grep -qi 'unknown authority' <<<"${version}" \
           && [[ "${insecure}" != true ]] && offer_insecure; then
        echo " Trying again without the certificate check (Enter keeps"
        echo " each answer):"
        (( try-- ))          # this try does not count
        continue
      else
        echo "   (a certificate problem: use the vCenter name exactly as it"
        echo "   appears in its certificate, not its IP address)"
      fi
    fi
    (( try < TRIES )) || die "${TRIES} failed logins"
    yesno " Try again?" || die "stopped"
  done
  [[ "${logged_in}" == true ]] || die "no working login - nothing saved"
  show_datacenters

  echo
  echo " Saving:"
  save_file "${work}/govc.env" "${LOGIN_FILE}"
  if [[ "${insecure}" == true ]]; then
    echo "   (no certificate: --insecure)"
  else
    save_file "${work}/ca.pem" "${CA_FILE}"
  fi
  echo
  echo " Done: the vCenter login works and is saved. Checking it once more:"
  echo
  "${HERE}/checks/4a1-vcenter-login.sh"
  procedure_next 4b "" "check every server: SSH, sudo, system, VM"
}

main "$@"
