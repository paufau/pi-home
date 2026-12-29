#!/usr/bin/env bash
# skip-music <text>: puts one liked track on the skip list, so sync-music does not download it.
# The text is a YouTube link, or a part of "<artist> - <title>" that only one liked track has.
# The file, if there is one, stays.
source "$(dirname "${BASH_SOURCE[0]}")/../../../lib/common.sh"

MAX_LISTED=10
VIDEO_ID_IN_LINK='(v=|youtu\.be/|/shorts/)([A-Za-z0-9_-]{11})'

# get_matches <liked> <text>: the liked lines the text points at.
get_matches() {
  local liked=$1 text=$2

  if [[ "$text" =~ $VIDEO_ID_IN_LINK ]]; then
    awk -F '\t' -v id="${BASH_REMATCH[2]}" '$1 == id' <<<"$liked"
    return 0
  fi

  # grep finds the line numbers in the names; sed prints those lines.
  sed -n -f <(cut -f 2 <<<"$liked" | LC_ALL=C.UTF-8 grep -inF -- "$text" | sed 's/:.*/p/') <<<"$liked"
}

# assert_one_match <matches> <text>
assert_one_match() {
  local matches=$1 text=$2
  local match_count
  match_count="$(grep -c . <<<"$matches" || true)"

  if [[ "$match_count" -eq 0 ]]; then
    die "no liked track matches: $text"
  fi

  if [[ "$match_count" -gt 1 ]]; then
    die "$match_count liked tracks match, be more exact or give a link:
$(cut -f 2 <<<"$matches" | head -n "$MAX_LISTED")"
  fi
}

# add_to_skip_list <id> <name>
add_to_skip_list() {
  local id=$1 name=$2
  local is_skipped
  is_skipped="$(to_bool grep -qs "^$id"$'\t' "$MUSIC_SKIPPED_FILE")"

  if [[ "$is_skipped" == true ]]; then
    echo "Already skipped: $name"
    return 0
  fi

  printf '%s\t%s\n' "$id" "$name" >>"$MUSIC_SKIPPED_FILE"
  echo "Will not be downloaded: $name"
}

main() {
  local text=${1:-}
  local liked matches

  load_config
  assert_music_config

  if [[ -z "$text" ]]; then
    die "nothing to look for"
  fi

  liked="$(get_liked_music)"
  matches="$(get_matches "$liked" "$text")"
  assert_one_match "$matches" "$text"
  add_to_skip_list "$(cut -f 1 <<<"$matches")" "$(cut -f 2 <<<"$matches")"
}

main "$@"
