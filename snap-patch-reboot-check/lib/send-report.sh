#!/bin/bash
#
# send-report.sh - build a MIME email (text + HTML body, attachments) and
# hand it to sendmail. Bash and coreutils (base64) only.
#
# Usage:
#   send-report.sh --from ADDR [--from-name NAME] --to ADDR [--to-name NAME]
#                  [--cc=ADDR]... --subject TEXT --text FILE --html FILE
#                  [--attach FILE]... --eml OUT.eml
#                  [--sendmail /usr/sbin/sendmail] [--no-send]
#
# The finished message is always saved as OUT.eml (it can be opened in any
# mail client, or sent later with:  sendmail -t -oi < OUT.eml).

set -euo pipefail
export LC_ALL=C

# Settings from the command line (see parse_options).
from=""
from_name=""
to=""
to_name=""
subject=""
text_file=""
html_file=""
eml_file=""
sendmail_program="/usr/sbin/sendmail"
send=true
cc=()
attachments=()

#######################################
# Prints an error to STDERR and exits.
# Arguments:
#   Exit code, then the message.
#######################################
die() {
  local code="$1"
  shift
  echo "send-report.sh: $*" >&2
  exit "${code}"
}

#######################################
# Reads the command line into the settings above and checks them.
# Arguments:
#   The command line (see the file header).
#######################################
parse_options() {
  local name
  local file
  while (( $# > 0 )); do
    case "$1" in
      --from)      from="$2"; shift ;;
      --from-name) from_name="$2"; shift ;;
      --to)        to="$2"; shift ;;
      --to-name)   to_name="$2"; shift ;;
      --cc=*)      cc+=("${1#--cc=}") ;;
      --cc)        cc+=("$2"); shift ;;
      --subject)   subject="$2"; shift ;;
      --text)      text_file="$2"; shift ;;
      --html)      html_file="$2"; shift ;;
      --attach)    attachments+=("$2"); shift ;;
      --eml)       eml_file="$2"; shift ;;
      --sendmail)  sendmail_program="$2"; shift ;;
      --no-send)   send=false ;;
      *)           die 2 "unknown option $1" ;;
    esac
    shift
  done
  for name in from to subject text html eml; do
    case "${name}" in
      from)    [[ -n "${from}" ]] ;;
      to)      [[ -n "${to}" ]] ;;
      subject) [[ -n "${subject}" ]] ;;
      text)    [[ -n "${text_file}" ]] ;;
      html)    [[ -n "${html_file}" ]] ;;
      eml)     [[ -n "${eml_file}" ]] ;;
    esac || die 2 "--${name} is required"
  done
  for file in "${text_file}" "${html_file}" "${attachments[@]}"; do
    [[ -r "${file}" ]] || die 1 "cannot read ${file}"
  done
}

#######################################
# Encodes a header value (RFC 2047) if it has anything but plain ASCII.
# Arguments:
#   The header value.
# Outputs:
#   The value, encoded if needed, to STDOUT.
#######################################
encode_header() {
  if [[ "$1" =~ [^[:print:]] ]] || grep -q '[^ -~]' <<<"$1"; then
    printf '=?UTF-8?B?%s?=' "$(printf '%s' "$1" | base64 -w0)"
  else
    printf '%s' "$1"
  fi
}

#######################################
# Formats an address as "Name <email>", or just "email" without a name.
# Arguments:
#   The name (may be empty), then the email address.
# Outputs:
#   The address to STDOUT.
#######################################
format_address() {
  if [[ -n "$1" ]]; then
    printf '%s <%s>' "$(encode_header "$1")" "$2"
  else
    printf '%s' "$2"
  fi
}

#######################################
# The MIME type of a file, from its extension.
# Arguments:
#   The file name.
# Outputs:
#   The MIME type to STDOUT.
#######################################
mime_type() {
  case "${1##*.}" in
    pdf)      echo "application/pdf" ;;
    html|htm) echo "text/html" ;;
    txt|log)  echo "text/plain" ;;
    *)        echo "application/octet-stream" ;;
  esac
}

#######################################
# Writes the whole message: headers, the text and HTML bodies (as
# alternatives), then the attachments.
# Globals:
#   The settings from parse_options.
# Outputs:
#   The message to STDOUT.
#######################################
write_message() {
  local mixed            # MIME part separators
  local alternative
  local cc_line
  local part
  local file
  local name
  mixed="=_sprc_mixed_$(date +%s)_$$"
  alternative="=_sprc_alt_$(date +%s)_$$"

  echo "From: $(format_address "${from_name}" "${from}")"
  echo "To: $(format_address "${to_name}" "${to}")"
  if (( ${#cc[@]} > 0 )); then
    cc_line="$(printf '%s, ' "${cc[@]}")"
    echo "Cc: ${cc_line%, }"
  fi
  echo "Subject: $(encode_header "${subject}")"
  echo "Date: $(date -R)"
  echo "Message-ID: <$(date +%Y%m%d%H%M%S).$$.${RANDOM}@$(hostname -f \
    2>/dev/null || hostname)>"
  echo "MIME-Version: 1.0"
  echo "Content-Type: multipart/mixed; boundary=\"${mixed}\""
  echo
  echo "This is a multi-part message in MIME format."
  echo
  echo "--${mixed}"
  echo "Content-Type: multipart/alternative; boundary=\"${alternative}\""
  echo
  for part in "text/plain:${text_file}" "text/html:${html_file}"; do
    echo "--${alternative}"
    echo "Content-Type: ${part%%:*}; charset=UTF-8"
    echo "Content-Transfer-Encoding: base64"
    echo
    base64 -w 76 "${part#*:}"
    echo
  done
  echo "--${alternative}--"
  echo
  for file in "${attachments[@]}"; do
    name="$(basename "${file}")"
    echo "--${mixed}"
    echo "Content-Type: $(mime_type "${file}"); name=\"${name}\""
    echo "Content-Disposition: attachment; filename=\"${name}\""
    echo "Content-Transfer-Encoding: base64"
    echo
    base64 -w 76 "${file}"
    echo
  done
  echo "--${mixed}--"
}

#######################################
# Saves the message, then sends it (unless --no-send).
# Arguments:
#   The command line (see the file header).
#######################################
main() {
  parse_options "$@"
  mkdir -p "$(dirname "${eml_file}")"
  umask 077
  write_message > "${eml_file}"
  echo "saved ${eml_file}"

  if [[ "${send}" != true ]]; then
    echo "not sent (sending disabled or sendmail missing)"
    exit 0
  fi
  [[ -x "${sendmail_program}" ]] \
    || die 1 "${sendmail_program} not found - message saved but NOT sent"
  "${sendmail_program}" -t -oi -f "${from}" < "${eml_file}"
  echo "sent to ${to}${cc[*]:+ (cc ${cc[*]})}"
}

main "$@"
