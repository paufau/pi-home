#!/usr/bin/env bash
# n8n runs the helpers in automations/n8n/helpers over SSH with a key of its own.

# The container name is from the store's compose file. The credential is named in the flow files.
N8N_CONTAINER=n8n
N8N_CREDENTIAL_ID=pi-home-ssh
N8N_FLOWS_DIR="$ROOT_DIR/automations/n8n/flows"
N8N_RUNNER="$ROOT_DIR/automations/n8n/run.sh"
N8N_HELPERS_DIR="$ROOT_DIR/automations/n8n/helpers"
N8N_SSH_KEY="$STATE_DIR/n8n-ssh-key"
N8N_KEY_COMMENT=pi-home-n8n

get_authorized_keys_file() { echo "$(getent passwd "$DATA_OWNER" | cut -d: -f6)/.ssh/authorized_keys"; }

# The authorized_keys line: whatever the key asks for, sshd runs run.sh.
get_n8n_key_line() { echo "command=\"$N8N_RUNNER\",restrict $(<"$N8N_SSH_KEY.pub")"; }

is_n8n_key_authorized() { grep -qxF "$(get_n8n_key_line)" "$(get_authorized_keys_file)" 2>/dev/null; }
is_n8n_up() { curl -fsS --max-time 5 -o /dev/null "http://127.0.0.1:$N8N_PORT/healthz"; }

# Without WEBHOOK_URL n8n builds the links it shows (form and webhook addresses) with "localhost".
N8N_URL_VAR=WEBHOOK_URL

get_n8n_public_url() { echo "http://$(hostname):$N8N_PORT/"; }
is_n8n_url_set() { [[ "$(get_container_env "$N8N_CONTAINER" "$N8N_URL_VAR")" == "$(get_n8n_public_url)" ]]; }

# get_n8n_webhook_url <path>: as a container on the Pi reaches it.
get_n8n_webhook_url() { echo "http://$(get_lan_ip):$N8N_PORT/webhook/$1"; }
