#!/usr/bin/env bash
# missing-music [text]: lists the liked tracks that have no file and are not on the skip list, each
# with its link and the reason the last sync gave. With a text, only the tracks whose name has it.
source "$(dirname "${BASH_SOURCE[0]}")/../../../lib/common.sh"

# get_reason <id>
get_reason() { awk -F '\t' -v id="$1" '$1 == id { print $2; exit }' "$MUSIC_FAILED_FILE" 2>/dev/null || true; }

# get_missing <liked> <text>: the liked lines of the missing tracks.
get_missing() {
  local liked=$1 text=$2
  local missing_ids
  missing_ids="$(get_missing_music_ids "$liked")"

  if [[ -z "$missing_ids" ]]; then
    return 0
  fi

  awk -F '\t' 'NR == FNR { is_missing[$1] = 1; next } is_missing[$1]' <(echo "$missing_ids") <(echo "$liked") |
    { LC_ALL=C.UTF-8 grep -iF -- "$text" || true; }
}

# print_missing <missing>
print_missing() {
  local id name reason

  echo "Music not downloaded: $(grep -c . <<<"$1")"

  while IFS=$'\t' read -r id name; do
    reason="$(get_reason "$id")"
    echo "$name: ${reason:-not tried yet}"
    echo "$YOUTUBE_MUSIC_URL$id"
  done <<<"$1"
}

main() {
  local text=${1:-}
  local liked missing

  load_config
  assert_music_config

  liked="$(get_liked_music)"
  missing="$(get_missing "$liked" "$text")"

  if [[ -z "$missing" ]]; then
    echo "No liked track is missing"
    return 0
  fi

  print_missing "$missing"
}

main "$@"
