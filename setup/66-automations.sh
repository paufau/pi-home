#!/usr/bin/env bash
# Lets n8n (from the CasaOS store) run the helpers in automations/n8n/helpers over SSH and loads
# the flows into it. The helpers read their secrets from .env; n8n holds only the SSH key.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

N8N_IMPORT_FILE=/tmp/pi-home-import.json

create_key() {
  if [[ -f "$N8N_SSH_KEY" ]]; then
    log_skip "$N8N_SSH_KEY exists"
    return 0
  fi

  log_step "create $N8N_SSH_KEY"
  mkdir -p "$STATE_DIR"
  ssh-keygen -q -t ed25519 -N "" -C "$N8N_KEY_COMMENT" -f "$N8N_SSH_KEY"
}

authorize_key() {
  local key_file key_line
  key_file="$(get_authorized_keys_file)"
  key_line="$(get_n8n_key_line)"

  if is_n8n_key_authorized; then
    log_skip "n8n key already allowed for $DATA_OWNER"
    return 0
  fi

  log_step "allow the n8n key for $DATA_OWNER"
  install -d -m 700 -o "$DATA_OWNER" -g "$DATA_OWNER" "$(dirname "$key_file")"
  touch "$key_file"
  sed -i "/ $N8N_KEY_COMMENT\$/d" "$key_file"
  echo "$key_line" >>"$key_file"
  chown "$DATA_OWNER:$DATA_OWNER" "$key_file"
  chmod 600 "$key_file"
}

assert_helpers_usable() {
  if ! runuser -u "$DATA_OWNER" -- test -r "$ROOT_DIR/.env" -a -x "$N8N_RUNNER"; then
    die "$DATA_OWNER cannot read $ROOT_DIR/.env or run $N8N_RUNNER"
  fi
}

run_n8n() { docker exec -u node "$N8N_CONTAINER" n8n "$@" >/dev/null; }

# import_into_n8n <workflow|credentials> <json>: the JSON goes in on stdin, it may hold the key.
import_into_n8n() {
  local kind=$1 json=$2

  docker exec -i -u node "$N8N_CONTAINER" sh -c "umask 077 && cat >$N8N_IMPORT_FILE" <<<"$json"
  run_n8n "import:$kind" --input="$N8N_IMPORT_FILE"
  docker exec -u node "$N8N_CONTAINER" rm -f "$N8N_IMPORT_FILE"
}

get_credential_json() {
  jq -n --arg id "$N8N_CREDENTIAL_ID" --arg host "$(get_lan_ip)" --arg user "$DATA_OWNER" --rawfile key "$N8N_SSH_KEY" \
    '[{id: $id, name: "pi-home", type: "sshPrivateKey", data: {host: $host, port: 22, username: $user, privateKey: $key}}]'
}

# n8n keeps credentials encrypted, so what was imported is remembered as a hash; the same for the flows.
import_credential() {
  local credential_json
  credential_json="$(get_credential_json)"

  if is_secret_applied n8n-credential "$credential_json"; then
    log_skip "n8n credential unchanged"
    return 0
  fi

  log_step "import the SSH credential into n8n"
  import_into_n8n credentials "$credential_json"
  remember_secret n8n-credential "$credential_json"
}

# import_flow <file>: an import replaces the flow in n8n and unpublishes it, so it is published again.
import_flow() {
  local file=$1
  local name flow_json
  name="$(basename "$file" .json)"
  flow_json="$(<"$file")"

  if is_secret_applied "n8n-flow-$name" "$flow_json"; then
    log_skip "flow $name unchanged"
    return 0
  fi

  log_step "import and publish flow $name"
  import_into_n8n workflow "$flow_json"
  run_n8n publish:workflow --id="$(jq -r .id <<<"$flow_json")"
  remember_secret "n8n-flow-$name" "$flow_json"
}

import_flows() {
  local file

  for file in "$N8N_FLOWS_DIR"/*.json; do
    import_flow "$file"
  done
}

print_steps() {
  if [[ -z "$TELEGRAM_BOT_TOKEN" || -z "$TELEGRAM_CHAT_ID" ]]; then
    print_step ".env: TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID"
  fi

  if ! is_n8n_url_set; then
    print_step "CasaOS: n8n > Settings > Environment variables > Add: $N8N_URL_VAR = $(get_n8n_public_url) > Save"
  fi

  print_step "$(get_n8n_public_url)form/torrent"
}

main() {
  load_config
  assert_root

  if [[ -z "$N8N_PORT" ]]; then
    log_skip "no automations (N8N_PORT is empty)"
    return 0
  fi

  assert_var_set DATA_OWNER
  assert_system_settled
  assert_docker
  assert_helpers_usable

  if ! is_container_running "$N8N_CONTAINER"; then
    log_warn "no running container $N8N_CONTAINER: n8n is not installed"
    print_step "CasaOS: App Store > n8n > Install"
    print_step "sudo ./setup.sh automations"
    return 0
  fi

  if ! has_command jq; then
    install_packages jq
  fi

  create_key
  authorize_key
  import_credential
  import_flows
  print_steps
}

main
