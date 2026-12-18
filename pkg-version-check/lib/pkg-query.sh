#!/bin/sh
#
# pkg-query.sh - runs ON each server (Ansible copies it there and runs it).
#
# For each word asked for, finds the INSTALLED packages whose name contains
# it (any case; with --exact: the package with exactly that name), and for
# each one prints the version(s) installed and the newest version the
# server's own repositories offer. It installs nothing and changes nothing;
# only with --refresh it first downloads fresh package lists
# (dnf makecache / apt-get update), which needs root.
#
# Usage: pkg-query.sh [--refresh] [--exact] WORD...
#
# Prints one line per fact, fields split by | (ASKED = the word as asked for):
#   TOOL|<dnf or apt>|<its version>
#   INSTALLED|ASKED|<name>|<version>|<arch>
#   LATEST|ASKED|<name>|<version>|<arch>|<repository>
#   UPDATE|ASKED|<name>|<version>|<arch>|<repository>   (newer than installed)
#   INREPOS|ASKED|<number>   (none installed: how many packages in the
#                             repositories have the word in their name)
#   NOTE|-|<text>
#   ERROR|ASKED or -|<text>
# Exit status: 0, or 1 if the server has neither dnf nor apt-get.
#
# Plain POSIX sh: works on RHEL 8/9/10 (and its copies) and Ubuntu.

LC_ALL=C
export LC_ALL
refresh=0
exact=0
while [ $# -gt 0 ]; do
  case "$1" in
    --refresh) refresh=1 ;;
    --exact)   exact=1 ;;
    *)         break ;;
  esac
  shift
done
err="$(mktemp 2>/dev/null || echo /tmp/pkg-query.$$)"
trap 'rm -f "$err" "$err.2" "$err.inst" "$err.latest"' EXIT

# The first 3 lines of the error file as ERROR lines for one word.
errors() {
  grep -v '^[[:space:]]*$' "$err" | head -3 | tr '|' '/' \
    | sed "s/^/ERROR|$1|/"
}

# Keeps, of the LATEST/UPDATE lines on stdin, those whose name|arch is
# installed (file $1: INSTALLED lines); a name with none of its installed
# arches in the repos keeps all its lines; a name not installed keeps all.
same_arch() {
  awk -F'|' '
    NR == FNR { ok[$3 "|" $5] = 1; has[$3] = 1; next }
    !has[$3] || ok[$3 "|" $5] { print; kept[$3] = 1; next }
    { other[$3] = other[$3] $0 "\n" }
    END { for (n in other) if (!kept[n]) printf "%s", other[n] }' "$1" -
}

# ---------------------------------------------------------------- dnf ----
# Some packages, all at once (one rpm and two dnf calls):
#   dnf_some ASKED NAME...
dnf_some() {
  a="$1"
  shift
  rpm -q --qf "INSTALLED|$a|%{NAME}|%{EPOCH}:%{VERSION}-%{RELEASE}|%{ARCH}\n" "$@" 2>/dev/null \
    | grep '^INSTALLED|' | sed 's/|(none):/|/' > "$err.inst"
  cat "$err.inst"
  for kind in LATEST UPDATE; do
    if [ "$kind" = LATEST ]; then which=--available; else which=--upgrades; fi
    dnf -q repoquery "$which" --latest-limit 1 \
        --qf "$kind|$a|%{name}|%{epoch}:%{version}-%{release}|%{arch}|%{repoid}" "$@" 2>"$err" \
      | sed "s/$kind|/\n$kind|/g" | grep "^$kind|" | grep -v '|@System$' | sed 's/|0:/|/' \
      | same_arch "$err.inst"
    [ "$kind" = LATEST ] && [ -s "$err" ] && errors "$a"
  done
}

query_dnf() {
  echo "TOOL|dnf|$(dnf --version 2>/dev/null | head -1)"
  if [ "$refresh" = 1 ]; then
    dnf -q makecache --refresh >/dev/null 2>"$err" \
      || echo "NOTE|-|could not refresh the package lists: $(head -1 "$err" | tr '|' '/')"
  fi
  for w in "$@"; do
    if [ "$exact" = 1 ]; then
      dnf_some "$w" "$w"
      continue
    fi
    names="$(rpm -qa --qf '%{NAME}\n' 2>/dev/null | grep -iF -- "$w" | sort -u)"
    if [ -z "$names" ]; then
      n="$(dnf -q repoquery --available --qf '%{name}' "*$w*" 2>"$err" \
           | grep -iF -- "$w" | sort -u | wc -l)"
      [ -s "$err" ] && errors "$w"
      echo "INREPOS|$w|$n"
      continue
    fi
    # shellcheck disable=SC2086  # names: one word each
    dnf_some "$w" $names
  done
}

# ---------------------------------------------------------------- apt ----
# Some packages, all at once: apt_some ASKED NAME...
apt_some() {
  a="$1"
  shift
  # ii = installed; hi = installed and on hold
  dpkg-query -W -f='${db:Status-Abbrev}|${Package}|${Version}|${Architecture}\n' "$@" 2>/dev/null \
    | awk -F'|' -v a="$a" '$1 ~ /^[ih]i/ {print "INSTALLED|" a "|" $2 "|" $3 "|" $4}' > "$err.inst"
  cat "$err.inst"
  # Each package's candidate (what apt would install) and its repository.
  # A candidate that is only in /var/lib/dpkg/status is in no repository.
  apt-cache policy "$@" 2>"$err" | awk -v a="$a" '
    /^[^ ].*:$/                       { p = $0; sub(/:$/, "", p); table = 0; done = 0; cand = ""; next }
    /^  Candidate:/                   { cand = $2; next }
    /^  Version table:/               { table = 1; next }
    table && /^ (\*\*\*|   ) [^ ]/    { v = ($1 == "***") ? $2 : $1; next }
    table && /^        [^ ]/ && !done {
      if (v == cand && cand != "(none)" && $2 != "/var/lib/dpkg/status") {
        host = $2; sub(/^[a-z]+:\/\//, "", host); sub(/\/.*/, "", host)
        name = p; sub(/:.*/, "", name)
        print "LATEST|" a "|" name "|" cand "|" $(NF-1) "|" host " " $3
        done = 1
      }
    }' > "$err.latest"
  grep -v '^N: Unable to locate' "$err" > "$err.2"; mv "$err.2" "$err"
  [ -s "$err" ] && errors "$a"
  cat "$err.latest"
  # UPDATE: the candidate is newer than the installed version.
  while IFS='|' read -r _ _ name cand arch repo; do
    inst="$(awk -F'|' -v n="$name" '$3 == n {print $4; exit}' "$err.inst")"
    if [ -n "$inst" ] && dpkg --compare-versions "$inst" lt "$cand"; then
      echo "UPDATE|$a|$name|$cand|$arch|$repo"
    fi
  done < "$err.latest"
}

query_apt() {
  echo "TOOL|apt|$(apt-get --version 2>/dev/null | head -1 | awk '{print $2}')"
  if [ "$refresh" = 1 ]; then
    apt-get -q update >/dev/null 2>"$err" \
      || echo "NOTE|-|could not refresh the package lists: $(grep -v '^W:' "$err" | head -1 | tr '|' '/')"
  fi
  for w in "$@"; do
    if [ "$exact" = 1 ]; then
      apt_some "$w" "$w"
      continue
    fi
    names="$(dpkg-query -W -f='${db:Status-Abbrev}|${Package}\n' 2>/dev/null \
             | awk -F'|' '$1 ~ /^[ih]i/ {print $2}' | grep -iF -- "$w" | sort -u)"
    if [ -z "$names" ]; then
      echo "INREPOS|$w|$(apt-cache pkgnames 2>/dev/null | grep -iF -- "$w" | sort -u | wc -l)"
      continue
    fi
    # shellcheck disable=SC2086  # names: one word each
    apt_some "$w" $names
  done
}

# --------------------------------------------------------------- main ----
if command -v dnf >/dev/null 2>&1; then
  query_dnf "$@"
elif command -v apt-get >/dev/null 2>&1; then
  query_apt "$@"
else
  echo "ERROR|-|this server has neither dnf nor apt-get"
  exit 1
fi
exit 0
