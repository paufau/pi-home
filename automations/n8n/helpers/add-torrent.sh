#!/usr/bin/env bash
# add-torrent <link>: gives qBittorrent a magnet link, or downloads the .torrent file at an
# http(s) address and gives it that. qBittorrent downloads into its default folder.
source "$(dirname "${BASH_SOURCE[0]}")/../../../lib/common.sh"

torrent_file=""

remove_temporary_files() {
  rm -f "$torrent_file"
  close_qbittorrent_session
}

# A .torrent file is a bencoded dictionary with an "info" key.
is_torrent_file() { [[ "$(head -c 1 "$1")" == d ]] && grep -qa '4:info' "$1"; }

# qBittorrent takes any address and fails later without a word, so the file is fetched and checked here.
download_torrent_file() {
  local link=$1

  torrent_file="$(mktemp)"

  if ! curl -fsSL --max-time 30 --proto '=http,https' --proto-redir '=http,https' -o "$torrent_file" "$link"; then
    die "cannot download $link"
  fi

  if ! is_torrent_file "$torrent_file"; then
    die "not a torrent file (does the site want a login?): $link"
  fi
}

main() {
  local link=${1:-}
  local answer

  load_config
  assert_var_set QBITTORRENT_PORT QBITTORRENT_USER QBITTORRENT_PASSWORD
  trap remove_temporary_files EXIT

  if [[ "$link" =~ ^magnet:\?[^[:space:]]+$ ]]; then
    assert_qbittorrent_session
    answer="$(call_qbittorrent torrents/add --form-string "urls=$link")"
  elif [[ "$link" =~ ^https?://[^[:space:]]+$ ]]; then
    download_torrent_file "$link"
    assert_qbittorrent_session
    answer="$(call_qbittorrent torrents/add -F "torrents=@$torrent_file;type=application/x-bittorrent;filename=link.torrent")"
  else
    die "not a magnet link or an http(s) address: $link"
  fi

  if [[ "$answer" == Fails* ]]; then
    die "qBittorrent did not take $link (is it there already?)"
  fi

  echo "Torrent added: $link"
}

main "$@"
