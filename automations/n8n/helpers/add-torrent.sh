#!/usr/bin/env bash
# add-torrent <link>: hands a magnet link or the address of a .torrent file to qBittorrent,
# which downloads into its default folder.
source "$(dirname "${BASH_SOURCE[0]}")/../../../lib/common.sh"

main() {
  local link=${1:-}
  local answer

  load_config
  assert_var_set QBITTORRENT_PORT QBITTORRENT_USER QBITTORRENT_PASSWORD

  if [[ ! "$link" =~ ^(magnet:\?|https?://)[^[:space:]]+$ ]]; then
    die "not a magnet link or an http(s) address: $link"
  fi

  assert_qbittorrent_session

  answer="$(call_qbittorrent torrents/add --form-string "urls=$link")"

  if [[ "$answer" == Fails* ]]; then
    die "qBittorrent did not take the link: $link"
  fi

  echo "Torrent added: $link"
}

main "$@"
