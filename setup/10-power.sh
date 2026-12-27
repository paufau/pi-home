#!/usr/bin/env bash
# Raises the USB current limit, for a Pi on a 5 A supply it cannot negotiate with (PoE HAT).
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

BOOT_CONFIG=/boot/firmware/config.txt
USB_MAX_CURRENT=usb_max_current_enable

get_last_section() {
  grep -E '^\[.*\]' "$1" | tail -n 1 || true
}

# set_boot_config <key> <value>
set_boot_config() {
  local key=$1 value=$2
  local has_key

  has_key="$(to_bool grep -q "^$key=" "$BOOT_CONFIG")"

  if [[ $has_key == true ]]; then
    sed -i "s/^$key=.*/$key=$value/" "$BOOT_CONFIG"
    return 0
  fi

  # A line appended under another [section] would only apply to that section.
  if [[ "$(get_last_section "$BOOT_CONFIG")" != "[all]" ]]; then
    printf '\n[all]\n' >>"$BOOT_CONFIG"
  fi

  printf '%s=%s\n' "$key" "$value" >>"$BOOT_CONFIG"
}

enable_usb_max_current() {
  if grep -qx "$USB_MAX_CURRENT=1" "$BOOT_CONFIG"; then
    log_skip "$USB_MAX_CURRENT=1 already in $BOOT_CONFIG"
    return 0
  fi

  log_step "$USB_MAX_CURRENT=1 in $BOOT_CONFIG"
  set_boot_config "$USB_MAX_CURRENT" 1
  request_reboot "$USB_MAX_CURRENT changed in $BOOT_CONFIG"
}

main() {
  load_config
  assert_root

  if [[ "$SHOULD_ENABLE_USB_MAX_CURRENT" != true ]]; then
    log_skip "USB current limit left alone (SHOULD_ENABLE_USB_MAX_CURRENT=false)"
    return 0
  fi

  if [[ ! -f "$BOOT_CONFIG" ]]; then
    die "$BOOT_CONFIG not found"
  fi

  enable_usb_max_current
}

main
