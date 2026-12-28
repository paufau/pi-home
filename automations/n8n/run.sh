#!/usr/bin/env bash
# The only command the n8n SSH key may run (command= in authorized_keys). n8n asks for
# "<helper> <text>"; the text reaches the helper as one argument and is never evaluated.
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/common.sh"

main() {
  local request=${SSH_ORIGINAL_COMMAND:-}
  local name text

  # The n8n SSH node puts "cd <working directory> && " in front of the command.
  if [[ "$request" == "cd "*" && "* ]]; then
    request="${request#cd * && }"
  fi

  name="${request%% *}"
  text="${request#"$name"}"
  text="${text# }"

  if [[ ! "$name" =~ ^[a-z][a-z-]*$ || ! -x "$N8N_HELPERS_DIR/$name.sh" ]]; then
    die "unknown helper: $name"
  fi

  exec "$N8N_HELPERS_DIR/$name.sh" "$text"
}

main
