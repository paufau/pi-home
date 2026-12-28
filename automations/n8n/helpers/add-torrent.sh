#!/usr/bin/env bash
# add-torrent <link>: gives qBittorrent a magnet link or the address of a .torrent file and waits
# until the torrent shows up. qBittorrent downloads into its default folder.
source "$(dirname "${BASH_SOURCE[0]}")/../../../lib/common.sh"

WAIT_SECONDS=30
tag="pi-home-$$-$RANDOM"

remove_tag_and_session() {
  if [[ -n "$qbittorrent_cookies" ]]; then
    call_qbittorrent torrents/deleteTags -o /dev/null --data-urlencode "tags=$tag" || true
  fi

  close_qbittorrent_session
}

get_last_log_id() { call_qbittorrent "log/main?last_known_id=-1" | jq '[.[].id] | max // -1'; }

# get_torrent_name: the name of the torrent carrying the tag; empty if there is none yet.
get_torrent_name() { call_qbittorrent "torrents/info?tag=$tag" | jq -r '.[0].name // empty'; }

# get_failure <last log id> <link>: what qBittorrent logged about the link since then; empty if nothing.
get_failure() {
  call_qbittorrent "log/main?normal=false&info=false&last_known_id=$1" |
    jq -r --arg link "$2" '[.[] | select(.message | contains($link))][0].message // empty'
}

# wait_for_torrent <last log id> <link>: prints the torrent's name. qBittorrent says "Ok." to any
# address and fetches it afterwards, so a good link shows as a torrent and a bad one as a log line.
wait_for_torrent() {
  local last_log_id=$1 link=$2
  local name failure second

  for ((second = 0; second < WAIT_SECONDS; second += 2)); do
    name="$(get_torrent_name)"

    if [[ -n "$name" ]]; then
      echo "$name"
      return 0
    fi

    failure="$(get_failure "$last_log_id" "$link")"

    if [[ -n "$failure" ]]; then
      die "$failure"
    fi

    sleep 2
  done

  die "qBittorrent added nothing for $link (is the torrent there already?)"
}

main() {
  local link=${1:-}
  local last_log_id name

  load_config
  assert_var_set QBITTORRENT_PORT QBITTORRENT_USER QBITTORRENT_PASSWORD

  if [[ ! "$link" =~ ^(magnet:\?|https?://)[^[:space:]]+$ ]]; then
    die "not a magnet link or an http(s) address: $link"
  fi

  trap remove_tag_and_session EXIT
  assert_qbittorrent_session
  last_log_id="$(get_last_log_id)"
  call_qbittorrent torrents/add -o /dev/null --form-string "urls=$link" --form-string "tags=$tag"
  name="$(wait_for_torrent "$last_log_id" "$link")"

  echo "Torrent added: $name"
}

main "$@"
