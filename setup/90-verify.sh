#!/usr/bin/env bash
# Read-only health check. Changes nothing.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

has_any_check_failed=false

# check <description> <command...>
check() {
  local description=$1
  shift

  if "$@" >/dev/null 2>&1; then
    printf '  \033[32mok\033[0m    %s\n' "$description"
    return 0
  fi

  printf '  \033[31mFAIL\033[0m  %s\n' "$description"
  has_any_check_failed=true
}

# get_disk runs in a subshell, so a missing SSD fails this check instead of ending the report.
is_root_on_ssd() { is_root_on_disk "$(get_disk "$SSD_DEVICE")"; }
has_iface_addr() { ip -4 -o addr show dev "$1" | grep -qF " $2 "; }
is_default_route_via() { ip route show default | grep -q "dev $1"; }
has_no_pending_work() { ! compgen -G "$STATE_DIR/pending-*"; }
is_usb_max_current_on() { vcgencmd get_config usb_max_current_enable | grep -qx 'usb_max_current_enable=1'; }
# throttled=0x0: no under-voltage and no throttling since boot.
is_power_stable() { vcgencmd get_throttled | grep -qx 'throttled=0x0'; }
is_pcie_gen3_active() { grep -qs '^8\.0 GT/s' /sys/bus/pci/devices/*/current_link_speed; }
# "AER: enabled with IRQ" is logged on every boot; only the error reports count.
has_no_pcie_errors() { ! dmesg | grep -qiE 'AER: .*error'; }
is_qbittorrent_ui_up() { curl -fsS --max-time 5 -o /dev/null "$(get_qbittorrent_url)/"; }
is_telegram_token_valid() { call_telegram getMe; }
is_n8n_form_up() { curl -fsS --max-time 5 -o /dev/null "http://127.0.0.1:$N8N_PORT/form/$1"; }
is_internet_reachable() { ping -c1 -W3 8.8.8.8; }
has_no_reboot_pending() { [[ -z "$(get_reboot_reason)" ]]; }
is_share_defined() { testparm -s 2>/dev/null | grep -qxF "[$1]"; }
is_port_in_use() { ss -lntuH "sport = :$1" | grep -q .; }
is_forwarding_on() { grep -qx 1 /proc/sys/net/ipv4/ip_forward; }
has_wanted_routes() { [[ "$(get_advertised_routes)" == "$(get_wanted_routes)" ]]; }
is_yt_dlp_usable() { "$YT_DLP" --version; }
is_owned_by() { [[ "$(stat -c %U "$1")" == "$2" ]]; }

check_boot() {
  echo "Boot"

  check "no reboot pending" has_no_reboot_pending

  if [[ -z "$SSD_DEVICE" ]]; then
    return 0
  fi

  check "root filesystem on $SSD_DEVICE" is_root_on_ssd

  if [[ -n "$BOOT_ORDER" ]]; then
    check "BOOT_ORDER=$BOOT_ORDER" is_boot_order "$BOOT_ORDER"
  fi
}

check_power() {
  echo "Power"

  if [[ "$SHOULD_ENABLE_USB_MAX_CURRENT" == true ]]; then
    check "usb_max_current_enable=1" is_usb_max_current_on
  fi

  check "no under-voltage or throttling since boot" is_power_stable

  if [[ "$SHOULD_ENABLE_PCIE_GEN3" == true ]]; then
    check "PCIe link at Gen 3 (8.0 GT/s)" is_pcie_gen3_active
    check "no PCIe link errors since boot" has_no_pcie_errors
  fi
}

check_network() {
  echo "Network"
  check "default route via $LAN_IFACE" is_default_route_via "$LAN_IFACE"

  if [[ "$LAN_MODE" == static ]]; then
    check "$LAN_IFACE has $LAN_ADDR" has_iface_addr "$LAN_IFACE" "$LAN_ADDR"
  fi

  check "internet reachable (ping 8.8.8.8)" is_internet_reachable
}

check_tailscale() {
  echo "Tailscale"
  check "tailscaled running" systemctl is-active tailscaled
  check "tailscaled enabled" systemctl is-enabled tailscaled
  check "connected to the tailnet" is_tailscale_connected
  check "advertised routes: $(get_wanted_routes)" has_wanted_routes

  if [[ -n "$(get_wanted_routes)" ]]; then
    check "ip_forward=1" is_forwarding_on
  fi
}

check_casaos() {
  echo "CasaOS"
  check "casaos running" systemctl is-active casaos
  check "casaos-gateway running" systemctl is-active casaos-gateway
  check "docker running" systemctl is-active docker
}

check_data_dirs() {
  local subdir

  echo "Data folders"

  if [[ "$SHOULD_REQUIRE_DATA_MOUNT" == true ]]; then
    check "$DATA_DIR is a mount point" mountpoint -q "$DATA_DIR"
  fi

  for subdir in $DATA_SUBDIRS; do
    check "$DATA_DIR/$subdir exists" test -d "$DATA_DIR/$subdir"
    check "$DATA_DIR/$subdir owned by $DATA_OWNER" is_owned_by "$DATA_DIR/$subdir" "$DATA_OWNER"
  done
}

check_immich() {
  local mounts host_path container_path

  if [[ -z "$IMMICH_UPLOAD_DIR" ]]; then
    return 0
  fi

  mounts="$(get_immich_mounts)"

  echo "Immich"
  check "$IMMICH_CONTAINER running" is_container_running "$IMMICH_CONTAINER"
  check "listening on :2283" is_port_in_use 2283

  while read -r host_path container_path; do
    check "volume $host_path -> $container_path" has_mount "$mounts" "$host_path" "$container_path"
  done < <(get_immich_volumes)
}

check_samba() {
  if [[ -z "$SAMBA_SHARE" ]]; then
    return 0
  fi

  echo "Network share"
  check "smbd running" systemctl is-active smbd
  check "avahi-daemon running (mDNS announcement)" systemctl is-active avahi-daemon
  check "share $SAMBA_SHARE defined" is_share_defined "$SAMBA_SHARE"
  check "SMB listening on :445" is_port_in_use 445
}

check_qbittorrent() {
  local download_dir

  if [[ -z "$QBITTORRENT_PORT" ]]; then
    return 0
  fi

  download_dir="$(get_qbittorrent_download_dir)"

  echo "qBittorrent"
  check "$QBITTORRENT_CONTAINER running" is_container_running "$QBITTORRENT_CONTAINER"
  check "Web UI port is $QBITTORRENT_PORT in the container and outside" is_qbittorrent_port_set
  check "Web UI answers on :$QBITTORRENT_PORT" is_qbittorrent_ui_up
  check "volume $download_dir -> $download_dir" has_qbittorrent_download_mount
  check "login with QBITTORRENT_USER and QBITTORRENT_PASSWORD" open_qbittorrent_session
  check "download folder and finish command set" has_wanted_qbittorrent_preferences
}

check_automations() {
  if [[ -z "$N8N_PORT" ]]; then
    return 0
  fi

  echo "Automations"
  check "n8n answers on :$N8N_PORT" is_n8n_up
  check "n8n key runs only the helpers, as $DATA_OWNER" is_n8n_key_authorized
  check "Telegram accepts TELEGRAM_BOT_TOKEN" is_telegram_token_valid
  check "flow torrent-add published (its form answers)" is_n8n_form_up torrent
  check "n8n builds its links with $(get_n8n_public_url)" is_n8n_url_set
}

check_music() {
  if [[ -z "$YOUTUBE_CLIENT_ID" ]]; then
    return 0
  fi

  echo "Music"
  check "yt-dlp runs" is_yt_dlp_usable
  check "$(get_music_dir) exists" test -d "$(get_music_dir)"
  check "YouTube login valid" is_youtube_login_valid

  if [[ -n "$N8N_PORT" ]]; then
    check "flow music-skip published (its form answers)" is_n8n_form_up music-skip
    check "flow music-missing published (its form answers)" is_n8n_form_up music-missing
  fi
}

# An interrupted module leaves a pending marker; the Pi can look healthy while a step is still owed.
check_setup() {
  echo "Setup"
  check "no unfinished setup steps (rerun the modules if this fails)" has_no_pending_work
}

main() {
  load_config
  assert_root
  trap close_qbittorrent_session EXIT

  check_boot
  check_power
  check_network
  check_tailscale
  check_casaos
  check_data_dirs
  check_immich
  check_samba
  check_qbittorrent
  check_automations
  check_music
  check_setup

  if [[ $has_any_check_failed == true ]]; then
    exit 1
  fi
}

main
