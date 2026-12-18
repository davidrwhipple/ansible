#!/bin/bash
#
# 4c-practice-patching.sh - PROCEDURE STEP 4c: practice patching. Changes NOTHING.
#
# Does everything the real run (4d-patch-servers.sh) does, except the snapshot, the
# update and the reboot: it checks every server, finds its VM, lists the
# updates waiting, checks the disk space, and writes and emails the report.
# Always do this first. If its report looks right, do step 4d.
#
# Usage: ./4c-practice-patching.sh [the same options as 4d-patch-servers.sh]
#   e.g.  ./4c-practice-patching.sh                     all servers in input/inventory.ini
#         ./4c-practice-patching.sh -l app01.example.com,db01.example.com       only these servers
#         ./4c-practice-patching.sh -h                  all the options
#
# It runs:  4d-patch-servers.sh --dry-run [your options]

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
case "${1:-}" in
  -h|--help)
    sed -n '2,/^set -uo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
    echo "The options of 4d-patch-servers.sh:"
    exec "${HERE}/4d-patch-servers.sh" --help
    ;;
esac
exec "${HERE}/4d-patch-servers.sh" --dry-run "$@"
