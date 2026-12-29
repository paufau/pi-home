#!/usr/bin/env bash
# sync-music: downloads every liked track that has no file in MUSIC_SYNC_DIR and is not in the skip
# list. Removing a like removes nothing. A track that does not download is tried again on every
# run; how many failed and why is printed when a track failed that had not failed in the last run.
# With MUSIC_LOG_LEVEL=debug it also prints how many tracks it added.
source "$(dirname "${BASH_SOURCE[0]}")/../../../lib/common.sh"

MAX_REASONS=5
MAX_LOGS=14
work_dir=""
log_file=""

assert_sync_ready() {
  if [[ $EUID -eq 0 ]]; then
    die "run as $DATA_OWNER: sudo -u $DATA_OWNER $0"
  fi

  if [[ ! -x "$YT_DLP" ]]; then
    die "yt-dlp is not installed: sudo ./setup.sh music"
  fi
}

assert_only_sync() {
  exec 9>"$MUSIC_LOCK_FILE"

  if ! flock -n 9; then
    die "a music sync is already running"
  fi
}

remove_work_dir() { rm -rf "$work_dir"; }

# yt-dlp keeps its unfinished files here, so only whole tracks reach the music folder.
create_work_dir() {
  trap remove_work_dir EXIT
  work_dir="$(mktemp -d)"
  log_file="$work_dir/log"
  mkdir -p "$MUSIC_LOG_DIR"
  touch "$log_file" "$MUSIC_ADDED_FILE" "$MUSIC_INDEX_FILE" "$MUSIC_FAILED_FILE"
}

# get_failed_ids <missing ids>: the ones this run did not add.
get_failed_ids() { grep -vxFf <(cut -f 1 "$MUSIC_ADDED_FILE") <<<"$1" || true; }

# start_log: yt-dlp writes to a file that stays; the oldest ones are removed.
start_log() {
  log_file="$MUSIC_LOG_DIR/$(date +%F-%H%M%S).log"
  find "$MUSIC_LOG_DIR" -name '*.log' | sort -r | tail -n "+$MAX_LOGS" | xargs -r rm -f
}

update_yt_dlp() { "$YT_DLP" --update >/dev/null 2>&1 || true; }

# download_tracks <ids>: one failed track does not stop the rest. Shows its progress on a terminal only.
download_tracks() {
  local ids=$1
  local sink=(cat)
  local options=(
    --batch-file - --ignore-errors --no-progress
    --format bestaudio --extract-audio --embed-metadata --embed-thumbnail
    --sleep-interval 2 --max-sleep-interval 5
    --print-to-file "after_move:%(id)s"$'\t'"%(filepath)s" "$MUSIC_ADDED_FILE"
    --paths "home:$(get_music_dir)" --paths "temp:$work_dir"
    --output "%(artist,uploader).80B - %(title).120B.%(ext)s"
  )

  if [[ -t 2 ]]; then
    sink=(tee /dev/stderr)
  fi

  # deno is next to yt-dlp.
  sed "s|^|$YOUTUBE_MUSIC_URL|" <<<"$ids" | PATH="$MUSIC_TOOLS_DIR:$PATH" "$YT_DLP" "${options[@]}" 2>&1 | "${sink[@]}" >"$log_file" || true
}

# remember_added: moves what yt-dlp finished into the index, also what a stopped run left behind.
# The index holds file names, not paths, so MUSIC_SYNC_DIR can be moved.
remember_added() {
  sed "s|"$'\t'".*/|"$'\t'"|" "$MUSIC_ADDED_FILE" >>"$MUSIC_INDEX_FILE"
  : >"$MUSIC_ADDED_FILE"
}

# get_failure <id>: the first sentence of the first error yt-dlp printed while it worked on the track.
get_failure() {
  local failure
  failure="$(awk -v start="Extracting URL: $YOUTUBE_MUSIC_URL$1" '
    index($0, start) { is_this_track = 1; next }
    /Extracting URL: / { is_this_track = 0 }
    is_this_track && /^ERROR: / { print; exit }' "$log_file")"
  failure="${failure#ERROR: }"
  failure="${failure#"[youtube] $1: "}"
  failure="${failure%%. *}"

  echo "${failure:-no reason given}"
}

# get_failures <ids>: lines of "<id><tab><reason>".
get_failures() {
  local id

  while read -r id; do
    printf '%s\t%s\n' "$id" "$(get_failure "$id")"
  done <<<"$1"
}

# print_summary <added count>
print_summary() {
  if [[ "$MUSIC_LOG_LEVEL" == debug ]]; then
    echo "Music sync finished: $1 added"
  fi
}

# report_failed <liked> <ids>: remembers the failed tracks with the reasons for missing-music.
report_failed() {
  local liked=$1 ids=$2
  local new_ids failures

  if [[ -z "$ids" ]]; then
    : >"$MUSIC_FAILED_FILE"
    return 0
  fi

  new_ids="$(grep -vxFf <(cut -f 1 "$MUSIC_FAILED_FILE") <<<"$ids" || true)"
  failures="$(get_failures "$ids")"
  echo "$failures" >"$MUSIC_FAILED_FILE"

  if [[ -z "$new_ids" ]]; then
    return 0
  fi

  echo "Music not downloaded: $(grep -c . <<<"$ids") of $(grep -c . <<<"$liked") liked"
  cut -f 2 <<<"$failures" | sort | uniq -c | sort -rn | head -n "$MAX_REASONS" | sed -E 's/^ *([0-9]+) /\1 x /'
  echo "The list: form music-missing"
}

main() {
  local liked missing_ids failed_ids added_count

  load_config

  if [[ -z "$YOUTUBE_CLIENT_ID" ]]; then
    return 0
  fi

  assert_music_config
  assert_sync_ready
  assert_only_sync
  create_work_dir
  remember_added

  liked="$(get_liked_music)"
  missing_ids="$(get_missing_music_ids "$liked")"

  if [[ -n "$missing_ids" ]]; then
    start_log
    update_yt_dlp
    download_tracks "$missing_ids"
  fi

  added_count="$(grep -c . "$MUSIC_ADDED_FILE" || true)"
  failed_ids="$(get_failed_ids "$missing_ids")"
  remember_added
  print_summary "$added_count"
  report_failed "$liked" "$failed_ids"
}

main "$@"
