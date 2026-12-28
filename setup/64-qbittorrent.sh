#!/usr/bin/env bash
# qBittorrent from the CasaOS store: prints what to change in the app (port, download folder),
# then sets the download folder and the "torrent finished" command in qBittorrent itself.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# print_app_steps <is_port_set> <has_download_mount>
print_app_steps() {
  local is_port_set=$1 has_download_mount=$2
  local download_dir
  download_dir="$(get_qbittorrent_download_dir)"

  if ! has_container "$QBITTORRENT_CONTAINER"; then
    log_warn "no container $QBITTORRENT_CONTAINER: qBittorrent is not installed"
    print_step "CasaOS: App Store > qBittorrent > Install > settings icon"
  else
    print_step "CasaOS: qBittorrent > Settings"
  fi

  if [[ "$is_port_set" == false ]]; then
    print_step "Web UI port: host $QBITTORRENT_PORT, container $QBITTORRENT_PORT"
    print_step "Environment variable $QBITTORRENT_PORT_VAR: $QBITTORRENT_PORT/tcp"
  fi

  if [[ "$has_download_mount" == false ]]; then
    print_step "Volumes > Add: host $download_dir, container $download_dir"
  fi

  print_step "Save"
  print_step "sudo ./setup.sh qbittorrent"
}

print_password_steps() {
  print_step "sudo docker logs $QBITTORRENT_CONTAINER 2>&1 | grep -i 'temporary password' | tail -n 1"
  print_step "http://$(get_lan_ip):$QBITTORRENT_PORT > log in as admin > Settings > Web UI > Password > Save"
  print_step ".env: QBITTORRENT_USER, QBITTORRENT_PASSWORD"
  print_step "sudo ./setup.sh qbittorrent"
}

apply_preferences() {
  local wanted_preferences

  trap close_qbittorrent_session EXIT
  assert_qbittorrent_session

  if has_wanted_qbittorrent_preferences; then
    log_skip "qBittorrent preferences already set"
    return 0
  fi

  wanted_preferences="$(get_wanted_qbittorrent_preferences)"
  log_step "qBittorrent preferences: $wanted_preferences"
  call_qbittorrent app/setPreferences -o /dev/null --data-urlencode "json=$wanted_preferences"
}

main() {
  local is_port_set has_download_mount

  load_config
  assert_root

  if [[ -z "$QBITTORRENT_PORT" ]]; then
    log_skip "no qBittorrent (QBITTORRENT_PORT is empty)"
    return 0
  fi

  assert_var_set DATA_DIR DATA_OWNER QBITTORRENT_DOWNLOAD_DIR
  assert_system_settled
  assert_data_dir_ready

  assert_docker

  if ! has_command jq; then
    install_packages jq
  fi

  create_data_dir "$(get_qbittorrent_download_dir)"

  is_port_set="$(to_bool is_qbittorrent_port_set)"
  has_download_mount="$(to_bool has_qbittorrent_download_mount)"

  if [[ "$is_port_set" == false || "$has_download_mount" == false ]]; then
    print_app_steps "$is_port_set" "$has_download_mount"
    return 0
  fi

  if [[ -z "$QBITTORRENT_PASSWORD" ]]; then
    print_password_steps
    return 0
  fi

  apply_preferences
}

main
