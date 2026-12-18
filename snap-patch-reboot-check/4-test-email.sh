#!/bin/bash
#
# 4-test-email.sh - PROCEDURE STEP 4 OF 7: test email.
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
#   ./4-test-email.sh
#   ./4-test-email.sh -h | --help
#
# Exit status: 0 = the test email arrived, 1 = email does not work here.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # this script's folder
readonly HERE
# shellcheck source=lib/checks-lib.sh
. "${HERE}/lib/checks-lib.sh"
check_options "$@"
# The program that sends email: patch_sendmail_program in settings/settings.yml.
SENDMAIL="$(procedure_setting "${inventory}" patch_sendmail_program /usr/sbin/sendmail)"
readonly SENDMAIL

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
  procedure_next 5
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
  procedure_banner 4 "test email (4-test-email.sh)"
  echo
  "${HERE}/checks/4a-mail.sh"
  [[ -x "${SENDMAIL}" ]] || no_email

  echo
  echo " A test email shows whether email works from this machine."
  read -e -r -p "   Send it to (your email address): " to || no_email
  to="${to// /}"
  if [[ -z "${to}" ]]; then
    echo "   No test email sent. Do this step again any time to test."
    procedure_next 5
    exit 0
  fi
  printf 'To: %s\nSubject: [snap-patch-reboot-check] test email from %s\n\n%s\n' \
    "${to}" "$(hostname -f 2>/dev/null || hostname)" \
    "If you can read this, snap-patch-reboot-check can email its reports." \
    | "${SENDMAIL}" -t || { echo "   sendmail would not take it."; no_email; }
  wait_for_queue
  echo
  echo " Look in the inbox of ${to} (and its spam folder; it can take a minute)."
  if procedure_yesno " Did the test email arrive?"; then
    echo
    echo " Email works: the reports will be emailed."
    procedure_next 5
    exit 0
  fi
  no_email
}

main
