#!/bin/bash
#
# 1a-system.sh - step 1, check a: is this machine's system supported?
#
# Supported: RHEL 8, 9, 10 (and Rocky, AlmaLinux, Oracle Linux,
# CentOS Stream 8/9/10), Ubuntu 20, 22, 24, 26.
# Run by 1-requirements.sh; you can also run it alone:  checks/1a-system.sh

set -uo pipefail
# shellcheck source=lib/checks-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib/checks-lib.sh"
check_options "$@"

echo "This machine's system"
find_os
if [[ -n "${family}" ]]; then
  ok "system" "${os_name}"
else
  miss "system" "${os_name} is not supported. Use RHEL 8/9/10 (or Rocky," \
    "AlmaLinux, Oracle Linux, CentOS Stream) or Ubuntu 20/22/24/26"
fi
check_done
