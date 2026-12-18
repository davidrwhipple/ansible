#!/bin/bash
#
# 1b-software.sh - step 1, check b: is the software this tool needs
# installed on this machine (ansible, jq, govc, ...)?
#
# Run by 1-requirements.sh (which can also install what is missing); you
# can also run it alone:  checks/1b-software.sh

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
check_options "$@"
find_os

#######################################
# Is a program installed? If not, its package can be installed.
# Arguments:
#   Label, program, package, and (optional) what it is for.
#######################################
check_command() {
  if command -v "$2" >/dev/null 2>&1; then
    ok "$1" "$(command -v "$2")"
  else
    miss "$1" "${4:-not found} - package: $3"
    need package "$3"
  fi
}

#######################################
# Can the PDF report be drawn? A real test: a one-page PDF.
#######################################
check_pdf() {
  local python
  local python_version
  local folder
  # "python version = 3.12.1 (...) (/usr/bin/python3.12)" -> the program
  python="$(ansible --version 2>/dev/null \
    | sed -n 's/.*python version = \([0-9.]*\).*(\(.*\))$/\2/p' | head -1)"
  if [[ -z "${python}" ]]; then
    warn "PDF report" "cannot test yet (install ansible-core first)"
    return
  fi
  folder="$(mktemp -d)"
  echo '{"title": "test", "blocks": [{"type": "text", "text": "test"}]}' \
    > "${folder}/test.json"
  python_version="$("${python}" -c \
    'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null)"
  if "${python}" "${TOOL_FOLDER}/lib/make-pdf.py" "${folder}/test.json" \
       "${folder}/test.pdf" 2>/dev/null \
     && [[ "$(head -c 5 "${folder}/test.pdf")" == "%PDF-" ]]; then
    ok "PDF report" "works (Python ${python_version})"
  else
    warn "PDF report" "does not work with Python ${python_version:-?} -" \
      "reports are sent as web page and text only"
  fi
  rm -rf "${folder}"
}

echo "Software on this machine"
if command -v ansible-playbook >/dev/null 2>&1; then
  # "ansible [core 2.16.3]" -> 2.16.3
  version="$(ansible --version 2>/dev/null \
    | sed -n 's/.*core \([0-9][0-9.]*\).*/\1/p' | head -1)"
  if [[ -n "${version}" ]] && version_ge "${version}" "${MIN_ANSIBLE}"; then
    ok "ansible-core" "${version}"
  else
    miss "ansible-core" "version ${version:-unknown} is too old (need" \
      "${MIN_ANSIBLE} or newer) - package: ansible-core"
    need package ansible-core
  fi
else
  miss "ansible-core" "not found - package: ansible-core"
  need package ansible-core
fi
if [[ "${family}" == ubuntu ]]; then
  package_getent=libc-bin
  package_ssh=openssh-client
else
  package_getent=glibc-common
  package_ssh=openssh-clients
fi
check_command "jq" jq jq "not found (reads vCenter's answers)"
check_pdf
check_command "base64" base64 coreutils
check_command "flock" flock util-linux "not found (one run at a time)"
check_command "getent" getent "${package_getent}"
check_command "ssh" ssh "${package_ssh}"
check_command "curl" curl curl "not found (needed to download govc)"
check_command "tar" tar tar
check_command "openssl" openssl openssl \
  "not found (step 4a uses it to read vCenter's certificate)"

# (Email is not checked here: it is used if this machine has it - step 3.)

# govc talks to vCenter.
if [[ -x "${GOVC}" ]]; then
  version="$("${GOVC}" version 2>/dev/null | awk '{print $2}')"   # "govc 0.56.2"
  if [[ -n "${version}" ]] && version_ge "${version}" "${MIN_GOVC}"; then
    ok "govc" "${version} (${GOVC})"
  else
    miss "govc" "version ${version:-unknown} is too old (need ${MIN_GOVC}" \
      "or newer)"
    need govc
  fi
else
  miss "govc" "not found at ${GOVC}"
  need govc
fi
check_done
