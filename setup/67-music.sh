#!/usr/bin/env bash
# Sets up the nightly copy of the YouTube Music likes: installs yt-dlp, creates the folder and logs
# in to YouTube. The copying is done by automations/n8n/helpers/sync-music.sh.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

GOOGLE_DEVICE_URL=https://oauth2.googleapis.com/device/code
YOUTUBE_SCOPE=https://www.googleapis.com/auth/youtube.readonly
DENO="$MUSIC_TOOLS_DIR/deno"
YT_DLP_URL=https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_linux_aarch64
DENO_URL=https://github.com/denoland/deno/releases/latest/download/deno-aarch64-unknown-linux-gnu.zip

create_owner_dirs() {
  install -d -o "$DATA_OWNER" -g "$DATA_OWNER" "$MUSIC_TOOLS_DIR"
  install -d -m 700 -o "$DATA_OWNER" -g "$DATA_OWNER" "$MUSIC_STATE_DIR"
}

install_yt_dlp() {
  if [[ -x "$YT_DLP" ]]; then
    log_skip "yt-dlp already installed"
    return 0
  fi

  log_step "install yt-dlp"
  download_file "$YT_DLP_URL" "$YT_DLP.new"
  chmod 755 "$YT_DLP.new"
  chown "$DATA_OWNER:$DATA_OWNER" "$YT_DLP.new"
  mv "$YT_DLP.new" "$YT_DLP"
}

# yt-dlp runs YouTube's player code with it.
install_deno() {
  local archive

  if [[ -x "$DENO" ]]; then
    log_skip "deno already installed"
    return 0
  fi

  log_step "install deno"
  archive="$(mktemp)"
  download_file "$DENO_URL" "$archive"
  unzip -q -o "$archive" deno -d "$MUSIC_TOOLS_DIR"
  rm -f "$archive"
  chown "$DATA_OWNER:$DATA_OWNER" "$DENO"
}

# has_json_key <json> <key>
has_json_key() { jq -e --arg key "$2" 'has($key)' <<<"$1" >/dev/null; }

# save_login <token answer>
save_login() {
  (
    umask 077
    write_file "$MUSIC_TOKEN_FILE" "$(jq -r .refresh_token <<<"$1")"
  )
  chown "$DATA_OWNER:$DATA_OWNER" "$MUSIC_TOKEN_FILE"
}

# print_publish_steps <token answer>: Google ends the login of an app in testing after a week.
print_publish_steps() {
  local is_login_temporary
  is_login_temporary="$(to_bool has_json_key "$1" refresh_token_expires_in)"

  if [[ "$is_login_temporary" != true ]]; then
    return 0
  fi

  print_step "Google Cloud console: Google Auth Platform > Audience > Publish app"
  print_step "sudo rm $MUSIC_TOKEN_FILE"
  print_step "sudo ./setup.sh music"
}

# wait_for_login <device code answer>: asks Google until the owner has opened the link.
wait_for_login() {
  local code=$1
  local device_code interval deadline answer error
  device_code="$(jq -r .device_code <<<"$code")"
  interval="$(jq -r '.interval // 5' <<<"$code")"
  deadline=$((SECONDS + $(jq -r '.expires_in // 1800' <<<"$code")))

  while ((SECONDS < deadline)); do
    sleep "$interval"
    answer="$(request_google_token "device_code=$device_code" grant_type=urn:ietf:params:oauth:grant-type:device_code)"
    error="$(jq -r '.error // empty' <<<"$answer")"

    if [[ -z "$error" ]]; then
      save_login "$answer"
      print_publish_steps "$answer"
      return 0
    fi

    if [[ "$error" == slow_down ]]; then
      interval=$((interval + 5))
    elif [[ "$error" != authorization_pending ]]; then
      die "Google refused the login: $(get_google_error "$answer")"
    fi
  done

  die "nobody opened the link in time: run this again"
}

log_in_to_youtube() {
  local code has_device_code

  if is_youtube_login_valid; then
    log_skip "YouTube login valid"
    return 0
  fi

  code="$(request_google "$GOOGLE_DEVICE_URL" "client_id=$YOUTUBE_CLIENT_ID" "scope=$YOUTUBE_SCOPE")"

  has_device_code="$(to_bool has_json_key "$code" device_code)"

  if [[ "$has_device_code" != true ]]; then
    die "Google refused to start the login (check YOUTUBE_CLIENT_ID): $(get_google_error "$code")"
  fi

  log_step "log in to YouTube: waiting for the link below to be opened"
  print_step "$(jq -r '"\(.verification_url)?user_code=\(.user_code)"' <<<"$code")"
  wait_for_login "$code"
}

print_steps() {
  if [[ -s "$MUSIC_INDEX_FILE" ]]; then
    return 0
  fi

  print_step "sudo -u $DATA_OWNER $N8N_HELPERS_DIR/sync-music.sh"
}

main() {
  load_config
  assert_root

  if [[ -z "$YOUTUBE_CLIENT_ID" ]]; then
    log_skip "no music sync (YOUTUBE_CLIENT_ID is empty)"
    return 0
  fi

  assert_music_config
  assert_system_settled
  assert_data_dir_ready

  install_missing_packages ffmpeg jq unzip
  create_owner_dirs
  install_yt_dlp
  install_deno
  create_data_dir "$(get_music_dir)"
  log_in_to_youtube
  print_steps
}

main
