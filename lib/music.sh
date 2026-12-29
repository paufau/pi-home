#!/usr/bin/env bash
# The liked music of a YouTube Music account, kept as files. The list comes from the YouTube Data
# API with a read-only login; the tracks come from yt-dlp, which uses no login.

GOOGLE_TOKEN_URL=https://oauth2.googleapis.com/token
YOUTUBE_API_URL=https://www.googleapis.com/youtube/v3
# The playlist id of "Liked music".
LIKED_MUSIC_PLAYLIST=LM

# Both folders belong to DATA_OWNER: the sync helper runs without root, and yt-dlp updates itself.
MUSIC_STATE_DIR="$STATE_DIR/music"
MUSIC_TOKEN_FILE="$MUSIC_STATE_DIR/refresh-token"
# Lines of "<video id><tab><file name>" and "<video id><tab><name>".
MUSIC_INDEX_FILE="$MUSIC_STATE_DIR/downloaded"
MUSIC_SKIPPED_FILE="$MUSIC_STATE_DIR/skipped"
# What yt-dlp has finished and the index does not hold yet: "<video id><tab><path>".
MUSIC_ADDED_FILE="$MUSIC_STATE_DIR/added"
# The tracks the last sync could not download: "<video id><tab><reason>".
MUSIC_FAILED_FILE="$MUSIC_STATE_DIR/failed"
# What yt-dlp printed, one file per sync that had something to download.
MUSIC_LOG_DIR="$MUSIC_STATE_DIR/logs"
MUSIC_LOCK_FILE="$MUSIC_STATE_DIR/lock"
MUSIC_TOOLS_DIR=/opt/pi-home/bin
YT_DLP="$MUSIC_TOOLS_DIR/yt-dlp"
YOUTUBE_MUSIC_URL=https://music.youtube.com/watch?v=

get_music_dir() { echo "$DATA_DIR/$MUSIC_SYNC_DIR"; }

assert_music_config() {
  assert_var_set YOUTUBE_CLIENT_ID YOUTUBE_CLIENT_SECRET MUSIC_SYNC_DIR DATA_DIR DATA_OWNER

  if [[ -n "$MUSIC_LOG_LEVEL" ]]; then
    assert_one_of MUSIC_LOG_LEVEL debug error
  fi
}

# request_google <url> <name=value...>: POST the fields. Prints the answer, an error answer too.
request_google() {
  local url=$1 field
  shift

  for field in "$@"; do
    to_curl_option data-urlencode "$field"
  done | curl -sS --max-time 30 -K - "$url"
}

# request_google_token <name=value...>: the same, to the token address as our client.
request_google_token() {
  request_google "$GOOGLE_TOKEN_URL" "client_id=$YOUTUBE_CLIENT_ID" "client_secret=$YOUTUBE_CLIENT_SECRET" "$@"
}

# get_google_error <answer>
get_google_error() { jq -r '.error_description // .error' <<<"$1"; }

# get_youtube_access_token: a short-lived token from the stored login; false if Google refuses.
get_youtube_access_token() {
  local answer
  answer="$(request_google_token grant_type=refresh_token "refresh_token=$(<"$MUSIC_TOKEN_FILE")")"

  jq -er '.access_token // empty' <<<"$answer"
}

is_youtube_login_valid() { [[ -s "$MUSIC_TOKEN_FILE" ]] && get_youtube_access_token >/dev/null 2>&1; }

# call_youtube <access token> <path and query>
call_youtube() {
  to_curl_option header "Authorization: Bearer $1" | curl -fsS --max-time 30 -K - "$YOUTUBE_API_URL/$2"
}

# get_liked_music: lines of "<video id><tab><artist> - <title>", newest like first.
get_liked_music() {
  local access_token page page_token=""

  if [[ ! -s "$MUSIC_TOKEN_FILE" ]] || ! access_token="$(get_youtube_access_token)"; then
    die "no valid YouTube login: sudo ./setup.sh music"
  fi

  while true; do
    page="$(call_youtube "$access_token" "playlistItems?playlistId=$LIKED_MUSIC_PLAYLIST&part=snippet&maxResults=50&pageToken=$page_token")"
    jq -r '.items[] | [.snippet.resourceId.videoId, "\(.snippet.videoOwnerChannelTitle // "?" | sub(" - Topic$"; "")) - \(.snippet.title)"] | @tsv' <<<"$page"
    page_token="$(jq -r '.nextPageToken // empty' <<<"$page")"

    if [[ -z "$page_token" ]]; then
      return 0
    fi
  done
}

# get_present_music_ids: the downloaded tracks whose file is still there.
get_present_music_ids() {
  local music_dir id file
  music_dir="$(get_music_dir)"

  while IFS=$'\t' read -r id file; do
    if [[ -f "$music_dir/$file" ]]; then
      echo "$id"
    fi
  done <"$MUSIC_INDEX_FILE"
}

# get_missing_music_ids <liked>: liked, without a file and not on the skip list.
get_missing_music_ids() {
  touch "$MUSIC_INDEX_FILE" "$MUSIC_SKIPPED_FILE"
  cut -f 1 <<<"$1" | grep -vxFf <(get_present_music_ids) | grep -vxFf <(cut -f 1 "$MUSIC_SKIPPED_FILE") || true
}
