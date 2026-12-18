#!/bin/bash
#
# 4a-mail.sh - step 4, check a: is there email on this machine (sendmail)?
#
# This tool does not set email up: it uses it if it is here. Without it each
# email is saved as a file (.eml) next to the report, so problems here are
# warnings.
# Run by 4-test-email.sh and before every run; you can also run it alone:
#   checks/4a-mail.sh

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
check_options "$@"

# The program that sends email: patch_sendmail_program in settings/settings.yml.
SENDMAIL="$(procedure_setting "${inventory}" patch_sendmail_program /usr/sbin/sendmail)"

echo "Email"
if [[ ! -x "${SENDMAIL}" ]]; then
  warn "email" "not available here (no ${SENDMAIL}) - reports are" \
    "saved as files, not emailed"
  check_done
fi
ok "sendmail" "${SENDMAIL}"
# Emails waiting on this machine: email may not be leaving it.
if command -v mailq >/dev/null 2>&1; then
  waiting="$(mailq 2>/dev/null \
    | grep -oiE '[0-9]+ requests?\.$|total requests: [0-9]+' \
    | grep -oE '[0-9]+$' | head -1)"
  if (( ${waiting:-0} > 0 )); then
    warn "email" "${waiting} email(s) waiting to leave this machine - email" \
      "may not work. Test it:  ./4-test-email.sh"
  fi
fi
check_done
