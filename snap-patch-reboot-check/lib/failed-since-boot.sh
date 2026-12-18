#!/bin/bash
#
# failed-since-boot.sh [SINCE] - services that failed since this boot, or
# since SINCE if given (seconds since 1970, from the server's own clock: the
# moment run step a ran), whichever is later.
#
# Runs on the server (as root, so it can read the whole journal). Reads only
# the messages written by systemd itself (process 1, "_PID=1"), which says
# "<unit>: Failed with result '...'" (older versions: "entered failed state")
# every time a service fails. A service that failed and then started again
# is listed too; "systemctl --failed" would no longer show it.
#
# Prints one line per service, tab-separated:
#   unit   time of its last failure (HH:MM:SS, server clock)   reason   count
# Nothing is printed when no service failed. Always exits 0.

# Keeps "unit<TAB>time<TAB>reason" from journal lines such as:
#   2026-12-15T16:09:00-0500 host systemd[1]: foo.service: Failed with
#   result 'exit-code'.
readonly PICK_FAILURES='s/^[0-9-]+T([0-9:]+)[^ ]* [^ ]+ systemd\[1\]: '\
'([^ ]+): (Failed with result .*|.*entered failed state.*)$/\2\t\1\t\3/p'

#######################################
# Prints systemd's own journal lines for this boot.
# Arguments:
#   SINCE (optional): only lines after this moment (seconds since 1970).
# Outputs:
#   Journal lines (short-iso format) to STDOUT.
#######################################
systemd_messages() {
  local since="$1"
  if [[ -n "${since}" ]]; then
    journalctl -b -q --no-pager -o short-iso --since "@${since}" _PID=1 \
      2>/dev/null
  else
    journalctl -b -q --no-pager -o short-iso _PID=1 2>/dev/null
  fi
}

#######################################
# Lists each failed service once: last time, last reason, number of failures.
# Arguments:
#   SINCE (optional): see the file header.
# Outputs:
#   One tab-separated line per service to STDOUT, sorted by name.
#######################################
main() {
  systemd_messages "${1:-}" \
    | sed -nE "${PICK_FAILURES}" \
    | awk -F'\t' '{ t[$1] = $2; r[$1] = $3; n[$1]++ }
        END { for (u in t) printf "%s\t%s\t%s\t%d\n", u, t[u], r[u], n[u] }' \
    | sort
  exit 0
}

main "$@"
