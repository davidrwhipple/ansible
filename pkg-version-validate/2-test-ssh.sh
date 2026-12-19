#!/bin/bash
#
# 2-test-ssh.sh - PROCEDURE STEP 2: test SSH to your servers.
# (The same file in all three tools: kernel-report, pkg-version-validate,
# snap-patch-reboot-validate.)
#
# The tool logs in to the servers with an SSH key, never a password. This
# script:
#   1. checks you have an SSH key; if not, offers to make one
#      (checks/2a-ssh-key.sh)
#   2. if no servers are listed in input/inventory.ini yet, offers to open it so
#      you can type them in
#   3. tries to log in to each server with the key; where that does not work
#      yet, offers to copy your key there (checks/2b-ssh-login.sh --fix).
#      Copying asks that server's password once; the first time it also asks
#      you to accept the server's "host key": type  yes
# Run it again whenever you add servers. It changes nothing on a server that
# already lets you in.
#
# Usage:
#   ./2-test-ssh.sh                 uses input/inventory.ini (in this folder)
#   ./2-test-ssh.sh -i OTHER.ini    another list of servers
#   ./2-test-ssh.sh -h | --help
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
# A file's path as shown: input/... in this tool's folder, ~/... at home.
# Arguments:
#   The path.
#######################################
shown() {
  local p="${1#"${HERE}"/}"
  printf '%s' "${p/#${HOME}\//\~/}"
}

#######################################
# Choice 1: opens the list of servers for the user to type them in.
# Returns:
#   0 if servers are listed (now).
#######################################
type_servers() {
  echo
  echo " Type their names, ${PROCEDURE_SERVERS_HOW}:"
  echo
  printf '     %s\n' "${PROCEDURE_SERVERS_EXAMPLE[@]}"
  echo
  echo " In vi: press  i  to type; when done press  Esc  then type  :wq  and Enter."
  echo
  read -r -p " Press Enter to open $(shown "${inventory}") ..." _ || return 1
  mkdir -p "$(dirname "${inventory}")"
  "${EDITOR:-vi}" "${inventory}"
  [[ -n "$(procedure_servers "${inventory}")" ]] && return 0
  echo " Still no servers in $(shown "${inventory}")."
  return 1
}

#######################################
# Choice 2: says where in settings/settings.yml the list of servers is set,
# and what to write there.
#######################################
show_setting() {
  local line
  local settings="settings/settings.yml"
  line="$(procedure_inventory_setting_line)"
  # Typed in another folder: the full path.
  [[ "$(pwd -P)" == "$(cd "${HERE}" && pwd -P)" ]] || settings="${HERE}/settings/settings.yml"
  echo
  echo " The list every step uses is set on line ${line} of the settings file."
  echo " To open it there, type:"
  echo
  echo "     vi +${line} ${settings}"
  echo
  echo " and change that line to the path of your list, for example:"
  echo
  echo "     ${PROCEDURE_INVENTORY_SETTING}: \"~/lists/servers.ini\""
  echo
  echo " (In vi: press  i  to type; when done press  Esc  then type  :wq  and Enter.)"
}

#######################################
# Choice 3: asks where the user's own list is (paste or type it), and uses
# it: saved in settings/settings.yml (every step then uses it), or for this
# time only (the NEXT lines then say -i FILE).
# Returns:
#   0 if a list with servers is now used.
#######################################
use_own_list() {
  local file
  local count
  echo
  echo " Paste (or type) where your list of servers is, e.g.  ~/lists/servers.ini"
  echo " (press Enter alone to go back)"
  while true; do
    read -e -r -p " File: " file || return 1
    file="${file#"${file%%[![:space:]]*}"}"; file="${file%"${file##*[![:space:]]}"}"
    file="${file#[\"\']}"; file="${file%[\"\']}"
    [[ -n "${file}" ]] || return 1
    file="${file/#\~/${HOME}}"
    if [[ ! -f "${file}" ]]; then
      echo "   Not found: ${file}  - try again (Enter alone to go back)"
      continue
    fi
    count="$(procedure_servers "${file}" | wc -l)"
    if (( count == 0 )); then
      echo "   No servers in ${file} (one name per line) - try another file"
      continue
    fi
    break
  done
  file="$(realpath -e "${file}")"
  inventory="${file}"
  echo "   ${count} server(s) in ${file}:"
  procedure_servers "${file}" | cut -f1 | head -n 10 | sed 's/^/     /'
  (( count > 10 )) && echo "     ..."
  echo
  if procedure_yesno " Save it in settings/settings.yml, so every step uses it (no -i needed)?" \
     && procedure_save_inventory_setting "${file}"; then
    PROCEDURE_KEEP_I=""
    echo "   Saved (${PROCEDURE_INVENTORY_SETTING}, line $(procedure_inventory_setting_line))."
  else
    printf -v PROCEDURE_KEEP_I -- '-i %q' "${file}"
    echo "   Using it this time (the NEXT lines keep  -i  with it for you)."
  fi
  return 0
}

#######################################
# If the list of servers has none yet, offers the choices: type them in,
# set the list in the settings, or paste where a list is.
# Returns:
#   0 if servers are listed (now); 1 if not (yet).
#######################################
servers_listed() {
  local choice
  [[ -n "$(procedure_servers "${inventory}")" ]] && return 0
  while true; do
    echo
    local why=""
    [[ -f "${inventory}" ]] && why="$(procedure_inventory_error "${inventory}")"
    if [[ -n "${why}" ]]; then
      echo " The list of servers could not be read: $(shown "${inventory}"), ${why}"
      echo " (a line is: name  ip=ADDRESS  # what it is for - only # starts a note)"
    elif [[ -f "${inventory}" ]]; then
      echo " No servers are listed yet in $(shown "${inventory}")."
    else
      echo " The list of servers was not found: $(shown "${inventory}")"
    fi
    echo
    echo " What would you like to do?"
    echo "   1  Open $(shown "${inventory}") (in vi) and type the servers in"
    echo "   2  Show me how to set the list in settings/settings.yml"
    echo "   3  I have a list (.ini) already: paste where it is   (the default)"
    read -r -p " Type 1, 2 or 3 and press Enter (anything else, or Enter alone: 3): " choice || return 1
    case "${choice}" in
      1) type_servers && return 0 ;;
      2) show_setting; return 1 ;;
      *) use_own_list && return 0 ;;   # 3, or anything else
    esac
  done
}

main() {
  procedure_banner 2 "test SSH to your servers (2-test-ssh.sh)"
  echo
  if ! "${HERE}/checks/2a-ssh-key.sh"; then
    if ! make_key; then
      procedure_next 2 "" "again, to make the key"
      exit 1
    fi
    echo
    "${HERE}/checks/2a-ssh-key.sh"
  fi
  if ! servers_listed; then
    procedure_next 2 "" "again, when your servers are listed"
    exit 1
  fi
  echo
  if "${HERE}/checks/2b-ssh-login.sh" --fix -i "${inventory}"; then
    procedure_next 3 "" "email is optional: skip to step 4a if you do not want it"
    exit 0
  fi
  echo
  echo "Some servers do not let you in yet: see the lines above."
  procedure_next 2 "" "again, after fixing them"
  exit 1
}

main
