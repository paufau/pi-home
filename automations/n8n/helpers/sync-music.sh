#!/usr/bin/env bash
# sync-music: downloads every liked track that has no file in MUSIC_SYNC_DIR and is not in the skip
# list. Removing a like removes nothing. A track that does not download is named once and tried
# again on every run. With MUSIC_LOG_LEVEL=debug it also prints how many tracks it added.
source "$(dirname "${BASH_SOURCE[0]}")/../../../lib/common.sh"

YOUTUBE_MUSIC_URL=https://music.youtube.com/watch?v=
MAX_LISTED=20
work_dir=""
log_file=""
added_file=""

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
  added_file="$work_dir/added"
  touch "$added_file" "$MUSIC_INDEX_FILE" "$MUSIC_SKIPPED_FILE" "$MUSIC_REPORTED_FILE"
}

# get_present_ids: the downloaded tracks whose file is still there.
get_present_ids() {
  local music_dir id file
  music_dir="$(get_music_dir)"

  while IFS=$'\t' read -r id file; do
    if [[ -f "$music_dir/$file" ]]; then
      echo "$id"
    fi
  done <"$MUSIC_INDEX_FILE"
}

# get_missing_ids <liked>
get_missing_ids() { cut -f 1 <<<"$1" | grep -vxFf <(get_present_ids) | grep -vxFf <(cut -f 1 "$MUSIC_SKIPPED_FILE") || true; }

# get_failed_ids <missing ids>: the ones this run did not add.
get_failed_ids() { grep -vxFf <(cut -f 1 "$added_file") <<<"$1" || true; }

update_yt_dlp() { "$YT_DLP" --update >/dev/null 2>&1 || true; }

# download_tracks <ids>: one failed track does not stop the rest. Shows its progress on a terminal only.
download_tracks() {
  local ids=$1
  local sink=(cat)
  local options=(
    --batch-file - --ignore-errors --no-progress
    --format bestaudio --extract-audio --embed-metadata --embed-thumbnail
    --sleep-interval 2 --max-sleep-interval 5
    --print-to-file "after_move:%(id)s"$'\t'"%(filepath)s" "$added_file"
    --paths "home:$(get_music_dir)" --paths "temp:$work_dir"
    --output "%(artist,uploader).80B - %(title).120B.%(ext)s"
  )

  if [[ -t 2 ]]; then
    sink=(tee /dev/stderr)
  fi

  # deno is next to yt-dlp.
  sed "s|^|$YOUTUBE_MUSIC_URL|" <<<"$ids" | PATH="$MUSIC_TOOLS_DIR:$PATH" "$YT_DLP" "${options[@]}" 2>&1 | "${sink[@]}" >"$log_file" || true
}

# The index holds file names, not paths, so MUSIC_SYNC_DIR can be moved.
remember_added() { sed "s|"$'\t'".*/|"$'\t'"|" "$added_file" >>"$MUSIC_INDEX_FILE"; }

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

print_summary() {
  if [[ "$MUSIC_LOG_LEVEL" == debug ]]; then
    echo "Music sync finished: $(wc -l <"$added_file") added"
  fi
}

# print_failed <liked> <ids>: only the tracks not named by an earlier run.
print_failed() {
  local liked=$1 ids=$2
  local new_ids id name

  new_ids="$(grep -vxFf "$MUSIC_REPORTED_FILE" <<<"$ids" || true)"

  if [[ -z "$new_ids" ]]; then
    return 0
  fi

  echo "Music not downloaded: $(wc -l <<<"$new_ids")"

  while read -r id; do
    name="$(awk -F '\t' -v id="$id" '$1 == id { print $2 }' <<<"$liked")"
    echo "$name: $(get_failure "$id")"
    echo "$YOUTUBE_MUSIC_URL$id"
  done < <(head -n "$MAX_LISTED" <<<"$new_ids")

  echo "$new_ids" >>"$MUSIC_REPORTED_FILE"
}

main() {
  local liked missing_ids

  load_config

  if [[ -z "$YOUTUBE_CLIENT_ID" ]]; then
    return 0
  fi

  assert_music_config
  assert_sync_ready
  assert_only_sync
  create_work_dir

  liked="$(get_liked_music)"
  missing_ids="$(get_missing_ids "$liked")"

  if [[ -n "$missing_ids" ]]; then
    update_yt_dlp
    download_tracks "$missing_ids"
    remember_added
  fi

  print_summary
  print_failed "$liked" "$(get_failed_ids "$missing_ids")"
}

main "$@"
