#!/bin/bash
#
# 3-test-email.sh - PROCEDURE STEP 3: test email.
# (The same file in all three tools: kernel-report, pkg-version-validate,
# snap-patch-reboot-validate.)
#
# The reports are emailed with this machine's sendmail (/usr/sbin/sendmail,
# or the program named in settings/settings.yml).
# This tool does not set email up: either it already works on this machine,
# or there is none. This step finds out which:
#   - sendmail is here: it sends a test email to the address you type, and
#     you say if it arrived.
#   - no sendmail here: email is not available. The tool still works: each
#     email is saved as a file (.eml) next to the report.
#
# Usage:
#   ./3-test-email.sh
#   ./3-test-email.sh -h | --help
#
# When the test email arrives, its address is saved in settings/settings.yml
# (the <tool>_email_to setting):
# the reports are emailed there.
#
# Exit status: 0 = the test email arrived, or no address was given (no
#              test); 1 = email does not work here.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # this script's folder
readonly HERE
# shellcheck source=lib/checks-lib.sh
. "${HERE}/lib/checks-lib.sh"
check_options "$@"


#######################################
# Says what happens without email, and ends the step.
#######################################
no_email() {
  echo
  echo " Email does not work from this machine. This tool does not set it up:"
  echo " if you want the reports emailed, ask your Linux or mail team to make"
  echo " sendmail work here, then do this step again."
  echo
  echo " Until then the tool still works: each email is saved as a file"
  echo " (.eml) next to the report."
  procedure_next 4a
  exit 1
}

#######################################
# Waits up to 30 seconds for the mail to leave this machine (when there is
# a mail queue to look at).
#######################################
wait_for_queue() {
  local waited
  command -v mailq >/dev/null 2>&1 || return 0
  echo "   sent; waiting for it to leave this machine ..."
  for (( waited = 0; waited < 30; waited += 5 )); do
    sleep 5
    if mailq 2>/dev/null | grep -qi "queue is empty\|total requests: 0"; then
      echo "   it left this machine."
      return 0
    fi
  done
  echo "   still waiting on this machine after 30 seconds:"
  mailq 2>/dev/null | grep -m1 '^ *(' | sed 's/^ */     /' | cut -c1-150
}

main() {
  local to
  procedure_banner 3 "test email (3-test-email.sh)"
  echo
  "${HERE}/checks/3a-mail.sh"
  [[ -x "${SENDMAIL}" ]] || no_email

  echo
  echo " A test email shows whether email works from this machine."
  # The address saved last time is typed in already: Enter keeps it.
  read -e -r -i "$(procedure_setting "${PROCEDURE_EMAIL_TO_SETTING}" "")" \
    -p "   Send it to (your email address): " to || no_email
  to="${to// /}"
  if [[ -z "${to}" ]]; then
    echo "   No test email sent. Do this step again any time to test."
    procedure_next 4a
    exit 0
  fi
  printf 'To: %s\nSubject: [%s] test email from %s\n\n%s\n' \
    "${to}" "${PROCEDURE_TOOL}" "$(hostname -f 2>/dev/null || hostname)" \
    "If you can read this, ${PROCEDURE_TOOL} can email its reports." \
    | "${SENDMAIL}" -t || { echo "   sendmail would not take it."; no_email; }
  wait_for_queue
  echo
  echo " Look in the inbox of ${to} (and its spam folder; it can take a minute)."
  if procedure_yesno " Did the test email arrive?"; then
    # The address that works is the one for the reports: the
    # <tool>_email_to setting. --email ADDR on a run still wins.
    procedure_save_setting "${PROCEDURE_EMAIL_TO_SETTING}" "${to}" \
      && rm -f "${HERE}/input/email.txt"
    echo
    echo " Email works. Every report will now be emailed there."
    echo "   Saved: ${to}"
    echo "   (in settings/settings.yml: ${PROCEDURE_EMAIL_TO_SETTING}; do this step again to change it)"
    procedure_next 4a
    exit 0
  fi
  no_email
}

main
