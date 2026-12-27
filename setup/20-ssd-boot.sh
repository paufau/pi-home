#!/usr/bin/env bash
# Moves the system to the SSD: sets the boot order, then clones the current drive with rpi-clone.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

RPI_CLONE=/usr/local/sbin/rpi-clone
RPI_CLONE_URL=https://raw.githubusercontent.com/geerlingguy/rpi-clone/master/rpi-clone

has_partitions() { lsblk -nro TYPE "$1" | grep -qx part; }
has_mounted_partitions() { lsblk -nro MOUNTPOINTS "$1" | grep -q .; }

# get_eeprom_config_with <boot order>: the current bootloader config with BOOT_ORDER replaced.
get_eeprom_config_with() {
  local boot_order=$1 current_config
  current_config="$(rpi-eeprom-config)"

  if grep -q '^BOOT_ORDER=' <<<"$current_config"; then
    sed "s/^BOOT_ORDER=.*/BOOT_ORDER=$boot_order/" <<<"$current_config"
    return 0
  fi

  printf '%s\nBOOT_ORDER=%s\n' "$current_config" "$boot_order"
}

set_boot_order() {
  local current_boot_order config_file

  if [[ -z "$BOOT_ORDER" ]]; then
    log_skip "boot order left alone (BOOT_ORDER is empty)"
    return 0
  fi

  if is_boot_order "$BOOT_ORDER"; then
    log_skip "boot order already $BOOT_ORDER"
    return 0
  fi

  current_boot_order="$(get_boot_order)"
  log_step "boot order $BOOT_ORDER (was ${current_boot_order:-unset})"
  config_file="$(mktemp)"
  get_eeprom_config_with "$BOOT_ORDER" >"$config_file"
  # Only staged here; the EEPROM is written during the next boot.
  rpi-eeprom-config --apply "$config_file"
  rm -f "$config_file"
  request_reboot "the boot order changed to $BOOT_ORDER"
}

assert_ssd_can_be_erased() {
  local ssd_disk=$1

  if has_mounted_partitions "$ssd_disk"; then
    die "$ssd_disk has mounted partitions: unmount them before cloning"
  fi

  if has_partitions "$ssd_disk" && [[ "$SHOULD_WIPE_SSD" != true ]]; then
    die "$ssd_disk already has partitions. If it holds a finished clone, reboot from it. To erase it, set SHOULD_WIPE_SSD=true"
  fi
}

install_rpi_clone() {
  install_packages rsync dosfstools

  if [[ -x "$RPI_CLONE" ]]; then
    return 0
  fi

  log_step "install rpi-clone"
  download_file "$RPI_CLONE_URL" "$RPI_CLONE"
  chmod +x "$RPI_CLONE"
}

clone_system() {
  local ssd_disk=$1
  log_step "clone $(get_root_disk) to $ssd_disk (this erases $ssd_disk)"
  # -U: ask nothing; stdin is closed.
  "$RPI_CLONE" "$(basename "$ssd_disk")" -U
}

main() {
  local ssd_disk next_step

  load_config
  assert_root

  if [[ -z "$SSD_DEVICE" ]]; then
    log_skip "no SSD migration (SSD_DEVICE is empty)"
    return 0
  fi

  ssd_disk="$(get_disk "$SSD_DEVICE")"
  set_boot_order

  if is_root_on_disk "$ssd_disk"; then
    log_skip "the system already runs from $ssd_disk"
    return 0
  fi

  assert_ssd_can_be_erased "$ssd_disk"
  install_rpi_clone
  clone_system "$ssd_disk"
  next_step="the system was cloned to $ssd_disk: power off, remove the old drive, power on"
  request_reboot "$next_step"
  log_warn "$next_step"
}

main
