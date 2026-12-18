#!/bin/bash
#
# make-package.sh - pack pkg-version-check into one tarball, to install at another
# client (site).
#
# Usage:
#   tools/make-package.sh [FOLDER]     write the tarball to FOLDER (default:
#                                      the current folder)
#   tools/make-package.sh -h | --help
#
# Creates pkg-version-check-YYYY-MM-DD_HH-MM.tar.gz. Everything is in one folder,
# pkg-version-check/, so at the other client:
#   tar -xzf pkg-version-check-YYYY-MM-DD_HH-MM.tar.gz -C ~
#   cd ~/pkg-version-check && ./pkg-version-check.sh --check
#
# Left out (belongs to this client, or to one run): any other *inventory*.ini,
# reports, logs, emails, editor/backup files.
# Blanked (this client's own): input/inventory.ini (only the example is
# packed), and in settings/settings.yml the customer's name, the email
# address(es) and the cc list. Every other setting is packed as it is.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # the tool's folder
readonly HERE
readonly NAME="pkg-version-check"
stage=""             # temporary copy, removed on exit (global: the trap needs it)

die() {
  echo "make-package.sh: $*" >&2
  exit 1
}

main() {
  local out_folder="${1:-${PWD}}"
  local tarball
  local list
  local settings

  case "${out_folder}" in
    -h|--help)
      sed -n '2,/^set -uo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
      exit 0
      ;;
  esac
  [[ -d "${out_folder}" ]] || die "no such folder: ${out_folder}"
  out_folder="$(cd "${out_folder}" && pwd)"
  tarball="${out_folder}/${NAME}-$(date +%Y-%m-%d_%H-%M).tar.gz"

  # Copy what belongs in the package to a clean folder, then pack that.
  stage="$(mktemp -d)"
  trap '[[ -n "${stage}" ]] && rm -rf "${stage}"' EXIT
  mkdir "${stage}/${NAME}"
  (
    cd "${HERE}" || exit 1
    find . \( -type f -o -type l \) \
      ! -path './.git/*' \
      ! -name '*.retry' ! -name '*.log' ! -name '*.eml' ! -name '*.pdf' \
      ! -name '*.html' ! -name '*.json' \
      ! -name '*~' ! -name '*.swp' ! -name '*.bak' ! -name '*.orig' \
      ! -name '*.tar.gz' ! -name '*.pyc' \
      ! \( -name '*inventory*.ini' ! -name 'inventory.ini' \) \
      -print0 \
      | cpio -0 -pdm --quiet "${stage}/${NAME}"
  ) || die "could not copy the files"

  # This client's own servers and names are not packed: the next one starts blank.
  cat >"${stage}/${NAME}/input/inventory.ini" <<'BLANK'
# Your servers: one name per line.
#
# For example (these two are only examples: the # in front means
# "not read"; type your own servers below, without a #):
#
# app01.example.com
# db01.example.com  ip=192.168.1.20
#
# ip=   the server's IP address, if its name is not in DNS.

BLANK
  settings="${stage}/${NAME}/settings/settings.yml"
  sed -i -e 's/^pkg_customer_name:.*/pkg_customer_name: ""/' \
         -e 's/^pkg_email_to:.*/pkg_email_to: ""/' \
         -e 's/^pkg_email_cc:.*/pkg_email_cc: []/' "${settings}" \
    || die "could not blank the settings"
  [[ -L "${stage}/${NAME}/ansible/group_vars/all.yml" ]] \
    || die "ansible/group_vars/all.yml must be a link to settings/settings.yml"

  # No email address may go out (the examples use example.com).
  if grep -rhoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z.]{2,}' "${stage}/${NAME}" \
       | grep -vE '@example\.(com|org)$' | grep -q .; then
    die "a file in the package holds an email address:" \
        "$(grep -rlE '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z.]{2,}' "${stage}/${NAME}" | sed "s|${stage}/||")"
  fi

  tar -czf "${tarball}" -C "${stage}" --owner=0 --group=0 "${NAME}" \
    || die "could not write ${tarball}"

  list="$(tar -tzf "${tarball}" | grep -v '/$')"
  echo "Package: ${tarball} ($(du -h "${tarball}" | cut -f1)," \
    "$(wc -l <<<"${list}") files)"
  sed 's/^/  /' <<<"${list}"
  echo
  echo "Install at the other client:"
  echo "  tar -xzf $(basename "${tarball}") -C ~"
  echo "  cd ~/${NAME} && ./pkg-version-check.sh --check     (then: usage.txt, SETUP)"
}

main "$@"
