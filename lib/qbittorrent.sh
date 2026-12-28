#!/usr/bin/env bash
# The qBittorrent app from the CasaOS store.

# Names from the store's compose file.
QBITTORRENT_CONTAINER=qbittorrent
QBITTORRENT_PORT_VAR=WEBUI_PORTS

qbittorrent_cookies=""

get_qbittorrent_url() { echo "http://127.0.0.1:$QBITTORRENT_PORT"; }
get_qbittorrent_download_dir() { echo "$DATA_DIR/$QBITTORRENT_DOWNLOAD_DIR"; }

# qBittorrent answers 401 to an address whose port is not the one it listens on, so the port in
# the container and the published one must both be QBITTORRENT_PORT.
is_qbittorrent_port_set() {
  local listen_port published_port
  listen_port="$(get_container_env "$QBITTORRENT_CONTAINER" "$QBITTORRENT_PORT_VAR")"
  published_port="$(get_published_port "$QBITTORRENT_CONTAINER" "$QBITTORRENT_PORT")"

  [[ "$listen_port" == "$QBITTORRENT_PORT/tcp" && "$published_port" == "$QBITTORRENT_PORT" ]]
}

# The download folder has the same path in the container, so a path qBittorrent reports is a path on the Pi.
has_qbittorrent_download_mount() {
  local download_dir
  download_dir="$(get_qbittorrent_download_dir)"

  has_mount "$(get_container_mounts "$QBITTORRENT_CONTAINER")" "$download_dir" "$download_dir"
}

close_qbittorrent_session() {
  if [[ -n "$qbittorrent_cookies" ]]; then
    rm -f "$qbittorrent_cookies"
  fi
}

# open_qbittorrent_session: log in with QBITTORRENT_USER and QBITTORRENT_PASSWORD; false if refused.
# Not for a subshell: it sets qbittorrent_cookies. The caller's EXIT trap calls close_qbittorrent_session.
open_qbittorrent_session() {
  qbittorrent_cookies="$(mktemp)"

  if ! printf '%s' "$QBITTORRENT_PASSWORD" | curl -fsS --max-time 15 -o /dev/null -c "$qbittorrent_cookies" \
    --data-urlencode "username=$QBITTORRENT_USER" --data-urlencode "password@-" \
    "$(get_qbittorrent_url)/api/v2/auth/login"; then
    return 1
  fi

  # Some versions answer 200 to a wrong password, without a cookie.
  grep -q SID "$qbittorrent_cookies"
}

assert_qbittorrent_session() {
  if ! open_qbittorrent_session; then
    die "qBittorrent refused the login: check QBITTORRENT_USER and QBITTORRENT_PASSWORD"
  fi
}

# call_qbittorrent <api path> <curl args...>: needs a session.
call_qbittorrent() {
  local api_path=$1
  shift
  curl -fsS --max-time 15 -b "$qbittorrent_cookies" "$@" "$(get_qbittorrent_url)/api/v2/$api_path"
}

# What qBittorrent runs when a torrent finishes: the webhook of flows/torrent-done.json. Empty without n8n.
get_torrent_done_command() {
  if [[ -z "$N8N_PORT" ]]; then
    return 0
  fi

  echo "curl -s -X POST $(get_n8n_webhook_url torrent-done) --data-urlencode \"name=%N\""
}

# The preferences the scripts own, as one JSON object with sorted keys.
get_wanted_qbittorrent_preferences() {
  jq -cSn --arg save_path "$(get_qbittorrent_download_dir)" --arg done_command "$(get_torrent_done_command)" \
    '{save_path: $save_path} + if $done_command == "" then {} else {autorun_enabled: true, autorun_program: $done_command} end'
}

# has_wanted_qbittorrent_preferences: needs a session.
has_wanted_qbittorrent_preferences() {
  local wanted_preferences current_preferences
  wanted_preferences="$(get_wanted_qbittorrent_preferences)"
  current_preferences="$(call_qbittorrent app/preferences | jq -cS --argjson wanted "$wanted_preferences" 'with_entries(select(.key | in($wanted)))')"

  [[ "$current_preferences" == "$wanted_preferences" ]]
}
