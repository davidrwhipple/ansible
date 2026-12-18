#!/bin/bash
#
# fs-report.sh - filesystem usage as a JSON array (runs on the target host).
#
#   fs-report.sh --all     every real filesystem (no tmpfs, devtmpfs,
#                          squashfs, overlay, iso9660 or efivarfs)
#   fs-report.sh PATH...   the filesystem holding each PATH (a missing PATH
#                          is measured at its nearest existing parent folder)
#
# Each element: {"path", "mount", "source", "fstype", "size", "avail",
# "pcent", "itotal", "iavail", "ipcent"}. size/avail in bytes, pcent/ipcent
# in %; inode fields are null where the filesystem does not report them.

export LC_ALL=C
readonly COLUMNS_WANTED="source,fstype,size,avail,pcent,itotal,iavail,ipcent,\
target"

#######################################
# Turns df output into one JSON object per filesystem.
# Arguments:
#   The path that was asked for ("" = use the mount point).
# Inputs:
#   df output (with a header line) on STDIN.
# Outputs:
#   One JSON object per line to STDOUT.
#######################################
to_json() {
  awk -v p="$1" '
    function js(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s)
                     return "\"" s "\"" }
    function num(s) { sub(/%$/, "", s); return (s ~ /^[0-9]+$/) ? s : "null" }
    NR > 1 {
      t = $9; for (i = 10; i <= NF; i++) t = t " " $i
      printf "{\"path\":%s,\"mount\":%s,\"source\":%s,\"fstype\":%s,", \
        js(p == "" ? t : p), js(t), js($1), js($2)
      printf "\"size\":%s,\"avail\":%s,\"pcent\":%s,", num($3), num($4), num($5)
      printf "\"itotal\":%s,\"iavail\":%s,\"ipcent\":%s}\n", \
        num($6), num($7), num($8)
    }'
}

#######################################
# Prints one JSON object per filesystem asked for.
# Arguments:
#   --all, or the paths to measure.
# Outputs:
#   JSON objects, one per line, to STDOUT.
#######################################
measure() {
  local path
  local existing
  if [[ "${1:-}" == "--all" ]]; then
    df -B1 --output="${COLUMNS_WANTED}" -x tmpfs -x devtmpfs -x squashfs \
      -x overlay -x iso9660 -x efivarfs 2>/dev/null \
      | to_json ""
    return
  fi
  for path in "$@"; do
    existing="${path}"
    while [[ ! -e "${existing}" ]]; do
      existing="$(dirname "${existing}")"
    done
    df -B1 --output="${COLUMNS_WANTED}" "${existing}" 2>/dev/null \
      | to_json "${path}"
  done
}

#######################################
# Wraps the objects in one JSON array.
# Arguments:
#   See measure.
# Outputs:
#   The JSON array to STDOUT.
#######################################
main() {
  measure "$@" \
    | awk 'BEGIN { printf "[" }
           { printf "%s%s", (NR > 1 ? "," : ""), $0 }
           END { print "]" }'
}

main "$@"
