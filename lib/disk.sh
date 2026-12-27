#!/usr/bin/env bash
# Disks and the bootloader's boot order.

# get_disk <device>: the real /dev path of a whole disk; follows /dev/disk/by-id links.
get_disk() {
  local device=$1 disk
  disk="$(readlink -f "$device")"

  if [[ ! -b "$disk" || "$(lsblk -dno TYPE "$disk")" != disk ]]; then
    die "$device is not a disk (see lsblk)"
  fi

  echo "$disk"
}

# The disk that holds the root filesystem, e.g. /dev/nvme0n1.
get_root_disk() {
  local root_partition
  root_partition="$(findmnt -no SOURCE /)"
  echo "/dev/$(lsblk -no PKNAME "$root_partition")"
}

is_root_on_disk() { [[ "$(get_root_disk)" == "$1" ]]; }

# BOOT_ORDER in the bootloader EEPROM, e.g. 0xf416; empty if it is not set.
get_boot_order() { rpi-eeprom-config | sed -n 's/^BOOT_ORDER=//p'; }

# is_boot_order <value>: case-insensitive.
is_boot_order() {
  local current_boot_order
  current_boot_order="$(get_boot_order)"
  [[ "${current_boot_order,,}" == "${1,,}" ]]
}
