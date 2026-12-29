#!/usr/bin/env bash
# notify <text>: sends the text to TELEGRAM_CHAT_ID, a long one as several messages.
source "$(dirname "${BASH_SOURCE[0]}")/../../../lib/common.sh"

# Text that comes from another helper's error output carries the colours of die.
get_plain_text() { sed $'s/\033\\[[0-9;]*m//g' <<<"$1"; }

# Telegram refuses a message over 4096 characters.
MAX_MESSAGE_LENGTH=3500

# send_message <text>
send_message() {
  call_telegram sendMessage --data-urlencode "chat_id=$TELEGRAM_CHAT_ID" --data-urlencode "text=$1"
}

# send_in_parts <text>: lines stay whole.
send_in_parts() {
  local part="" line

  while IFS= read -r line; do
    if [[ -n "$part" && $((${#part} + ${#line})) -ge $MAX_MESSAGE_LENGTH ]]; then
      send_message "$part" || return 1
      part=""
    fi

    part+="${line:0:MAX_MESSAGE_LENGTH}"$'\n'
  done <<<"$1"

  send_message "$part"
}

main() {
  local text
  text="$(get_plain_text "${1:-}")"

  load_config
  assert_var_set TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID

  if [[ -z "$text" ]]; then
    die "nothing to send"
  fi

  if ! send_in_parts "$text"; then
    die "Telegram refused the message: write to the bot first, and TELEGRAM_CHAT_ID must be your id, not the bot's"
  fi
}

main "$@"
