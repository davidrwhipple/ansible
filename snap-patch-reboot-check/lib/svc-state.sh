#!/bin/bash
#
# svc-state.sh - the state of every systemd service on this host, as JSON:
#   {"sshd.service": {"active": "active", "sub": "running",
#                     "enabled": "enabled"}, ...}
# active/sub come from "systemctl list-units --all", enabled from
# "systemctl list-unit-files". A service that is installed but not loaded is
# reported as inactive/dead. Read-only.

export LC_ALL=C

#######################################
# Prints every service from both systemctl lists, one per line:
#   F <service> <enabled state>          (installed unit files)
#   U <service> <active> <sub>           (loaded units)
# Outputs:
#   The lines above to STDOUT.
#######################################
list_services() {
  systemctl list-unit-files --type=service --no-legend --no-pager \
    2>/dev/null \
    | awk 'NF >= 2 { print "F", $1, $2 }'
  systemctl list-units --type=service --all --no-legend --no-pager --plain \
    2>/dev/null \
    | awk 'NF >= 4 { print "U", $1, $3, $4 }'
}

#######################################
# Joins the two lists into one JSON object (templates such as foo@.service
# are left out; their instances are listed).
# Outputs:
#   The JSON object to STDOUT.
#######################################
main() {
  list_services | awk '
    $1 == "F" { en[$2] = $3; seen[$2] = 1; next }
    $1 == "U" { ac[$2] = $3; sb[$2] = $4; seen[$2] = 1 }
    END {
      printf "{"
      n = 0
      for (s in seen) {
        if (s ~ /@\.service$/) continue
        a = (s in ac) ? ac[s] : "inactive"
        b = (s in sb) ? sb[s] : "dead"
        e = (s in en) ? en[s] : "-"
        k = s
        gsub(/["\\]/, "", k)
        printf "%s\"%s\":{\"active\":\"%s\",\"sub\":\"%s\",", \
          (n++ ? "," : ""), k, a, b
        printf "\"enabled\":\"%s\"}", e
      }
      print "}"
    }'
}

main "$@"
