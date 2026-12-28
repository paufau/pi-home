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
is_internet_reachable() { ping -c1 -W3 8.8.8.8; }
has_no_reboot_pending() { [[ -z "$(get_reboot_reason)" ]]; }
is_share_defined() { testparm -s 2>/dev/null | grep -qxF "[$1]"; }
is_port_in_use() { ss -lntuH "sport = :$1" | grep -q .; }
is_immich_upload_dir_applied() { [[ "$(get_file_var "$IMMICH_ENV" UPLOAD_LOCATION)" == "$(get_immich_upload_dir)" ]]; }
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
  local upload_dir external_dir

  if [[ -z "$IMMICH_UPLOAD_DIR" ]]; then
    return 0
  fi

  upload_dir="$(get_immich_upload_dir)"

  echo "Immich"
  check "server running" is_immich_service_running immich-server
  check "database running" is_immich_service_running database
  check "listening on :2283" is_port_in_use 2283
  check "uploads go to $upload_dir" is_immich_upload_dir_applied
  check "$upload_dir exists" test -d "$upload_dir"

  for external_dir in $IMMICH_EXTERNAL_DIRS; do
    check "external folder $DATA_DIR/$external_dir exists" test -d "$DATA_DIR/$external_dir"
  done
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

# An interrupted module leaves a pending marker; the Pi can look healthy while a step is still owed.
check_setup() {
  echo "Setup"
  check "no unfinished setup steps (rerun the modules if this fails)" has_no_pending_work
}

main() {
  load_config
  assert_root

  check_boot
  check_power
  check_network
  check_tailscale
  check_casaos
  check_data_dirs
  check_immich
  check_samba
  check_setup

  if [[ $has_any_check_failed == true ]]; then
    exit 1
  fi
}

main
