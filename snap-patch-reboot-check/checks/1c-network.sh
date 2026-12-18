#!/bin/bash
#
# 1c-network.sh - step 1, check c: can this machine download what it
# needs? (its package sources, and GitHub for govc)
#
# Slow (up to about 3 minutes when nothing answers: every try has a time
# limit). Problems here are warnings: the tool itself does not need the
# internet, only installing does. Skip it with: 1-requirements.sh --no-network
# Run by 1-requirements.sh; you can also run it alone:  checks/1c-network.sh

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
check_options "$@"
find_os

echo "Downloads (network) - checking, this can take up to 3 minutes ..."
if [[ "${family}" == rhel ]]; then
  # -C: read the list from this machine only (no network, cannot hang)
  enabled="$(timeout 30 dnf -q -C repolist --enabled 2>/dev/null \
    | awk 'NR > 1 {print $1}' | paste -sd' ' -)"
  if [[ -z "${enabled}" ]]; then
    warn "dnf repositories" "none turned on - packages cannot be installed"
    if command -v subscription-manager >/dev/null 2>&1; then
      info "RHEL: is this machine registered?  sudo subscription-manager status"
    fi
  elif out="$(timeout 120 dnf -q makecache --refresh \
               --setopt=timeout=15 --setopt=retries=1 2>&1)"; then
    ok "dnf repositories" "reachable: ${enabled}"
    need sources-ok
  else
    warn "dnf repositories" "turned on but not reachable: $(grep -m1 \
      -iE 'error|fail|cannot' <<<"${out}" | cut -c1-70)"
    [[ -n "${out}" ]] || info "no answer within 2 minutes"
    info "ask your team about the proxy, DNS or firewall"
  fi
else
  urls="$(grep -hoE 'https?://[^ ]+' /etc/apt/sources.list \
    /etc/apt/sources.list.d/* 2>/dev/null | sort -u | head -5)"
  reached=""
  for url in ${urls}; do
    code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 -I "${url}")"
    if [[ "${code}" =~ ^(2|3) ]]; then
      reached="${url}"
      break
    fi
  done
  if [[ -n "${reached}" ]]; then
    ok "apt sources" "reachable: ${reached}"
    need sources-ok
  elif [[ -z "${urls}" ]]; then
    warn "apt sources" "none set up - packages cannot be installed"
  else
    warn "apt sources" "not reachable ($(head -1 <<<"${urls}"))"
    info "ask your team about the proxy, DNS or firewall"
  fi
fi
if code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 -I \
     "${GOVC_DOWNLOADS}/latest")" && [[ "${code}" =~ ^(2|3) ]]; then
  ok "internet (GitHub)" "reachable"
  need github-ok
else
  warn "internet (GitHub)" "not reachable - govc must be copied here by hand" \
    "(usage.txt, step 1)"
fi
check_done
