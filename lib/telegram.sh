#!/usr/bin/env bash
# The Telegram bot that reports what the automations did.

# call_telegram <method> <curl args...>: the token is part of the address, so the address goes
# to curl on stdin and not as an argument.
call_telegram() {
  local method=$1
  shift
  to_curl_option url "https://api.telegram.org/bot$TELEGRAM_BOT_TOKEN/$method" | curl -fsS --max-time 15 -o /dev/null -K - "$@"
}
