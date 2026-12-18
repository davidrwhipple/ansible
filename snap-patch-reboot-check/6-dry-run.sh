#!/bin/bash
#
# 6-dry-run.sh - PROCEDURE STEP 6 OF 7: the practice run. Changes NOTHING.
#
# Does everything the real run (7-run.sh) does, except the snapshot, the
# update and the reboot: it checks every server, finds its VM, lists the
# updates waiting, checks the disk space, and writes and emails the report.
# Always do this first. If its report looks right, do step 7.
#
# Usage: ./6-dry-run.sh [the same options as 7-run.sh]
#   e.g.  ./6-dry-run.sh                     all servers in input/inventory.ini
#         ./6-dry-run.sh -l app01.example.com,db01.example.com       only these servers
#         ./6-dry-run.sh -h                  all the options
#
# It runs:  7-run.sh --dry-run [your options]

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
case "${1:-}" in
  -h|--help)
    sed -n '2,/^set -uo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
    echo "The options of 7-run.sh:"
    exec "${HERE}/7-run.sh" --help
    ;;
esac
exec "${HERE}/7-run.sh" --dry-run "$@"
