#!/bin/bash
#
# 3-test-ssh.sh - PROCEDURE STEP 3 OF 7: test SSH to your servers.
#
# The tool logs in to the servers with an SSH key, never a password. This
# script:
#   1. checks you have an SSH key; if not, offers to make one
#      (checks/3a-ssh-key.sh)
#   2. if no servers are listed in input/inventory.ini yet, offers to open it so
#      you can type them in
#   3. tries to log in to each server with the key; where that does not work
#      yet, offers to copy your key there (checks/3b-ssh-login.sh --fix).
#      Copying asks that server's password once; the first time it also asks
#      you to accept the server's "host key": type  yes
# Run it again whenever you add servers. It changes nothing on a server that
# already lets you in.
#
# Usage:
#   ./3-test-ssh.sh                 uses input/inventory.ini (in this folder)
#   ./3-test-ssh.sh -i OTHER.ini    another list of servers
#   ./3-test-ssh.sh -h | --help
#
# Exit status: 0 = your key works on every server, 1 = not (yet).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # this script's folder
readonly HERE
# shellcheck source=lib/checks-lib.sh
. "${HERE}/lib/checks-lib.sh"
check_options "$@"

#######################################
# Makes an SSH key (asks first).
# Returns:
#   0 if a key was made.
#######################################
make_key() {
  echo
  echo " You need an SSH key. Making one takes a few seconds."
  echo " It asks for a \"passphrase\": just press Enter, twice (no passphrase)."
  procedure_yesno " Make the key now?" || return 1
  mkdir -p ~/.ssh && chmod 700 ~/.ssh
  ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519
}

#######################################
# If the inventory lists no servers, explains it and offers to open it.
# Returns:
#   0 if servers are listed (now).
#######################################
servers_listed() {
  [[ -n "$(procedure_servers "${inventory}")" ]] && return 0
  echo
  echo " No servers are listed yet in ${inventory}."
  echo " Type their names, one per line, in the order to patch them:"
  echo
  echo "     app01.example.com"
  echo "     db01.example.com"
  echo
  echo " In vi: press  i  to type; when done press  Esc  then type  :wq  and Enter."
  echo
  procedure_yesno " Open ${inventory#"${HERE}"/} now, to type them in?" || return 1
  "${EDITOR:-vi}" "${inventory}"
  [[ -n "$(procedure_servers "${inventory}")" ]]
}

main() {
  procedure_banner 3 "test SSH to your servers (3-test-ssh.sh)"
  echo
  if ! "${HERE}/checks/3a-ssh-key.sh"; then
    if ! make_key; then
      procedure_next 3 "" "again, to make the key"
      exit 1
    fi
    echo
    "${HERE}/checks/3a-ssh-key.sh"
  fi
  if ! servers_listed; then
    procedure_next 3 "" "again, after you list your servers in ${inventory#"${HERE}"/}"
    exit 1
  fi
  echo
  if "${HERE}/checks/3b-ssh-login.sh" --fix -i "${inventory}"; then
    procedure_next 4 "" "email is optional: skip to step 5 if you do not want it"
    exit 0
  fi
  echo
  echo "Some servers do not let you in yet: see the lines above."
  procedure_next 3 "" "again, after fixing them"
  exit 1
}

main
