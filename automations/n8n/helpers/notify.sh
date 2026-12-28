#!/usr/bin/env bash
# notify <text>: sends the text to TELEGRAM_CHAT_ID.
source "$(dirname "${BASH_SOURCE[0]}")/../../../lib/common.sh"

# Text that comes from another helper's error output carries the colours of die.
get_plain_text() { sed $'s/\033\\[[0-9;]*m//g' <<<"$1"; }

main() {
  local text
  text="$(get_plain_text "${1:-}")"

  load_config
  assert_var_set TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID

  if [[ -z "$text" ]]; then
    die "nothing to send"
  fi

  if ! call_telegram sendMessage --data-urlencode "chat_id=$TELEGRAM_CHAT_ID" --data-urlencode "text=$text"; then
    die "Telegram refused the message: write to the bot first, and TELEGRAM_CHAT_ID must be your id, not the bot's"
  fi
}

main "$@"
