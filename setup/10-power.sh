#!/usr/bin/env bash
# Boot settings in config.txt: the USB current limit, for a Pi on a 5 A supply it cannot negotiate
# with (PoE HAT), and the PCIe link speed.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

BOOT_CONFIG=/boot/firmware/config.txt
USB_MAX_CURRENT=usb_max_current_enable
PCIE_GEN3_LINE=dtparam=pciex1_gen=3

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

  append_boot_config_line "$key=$value"
}

append_boot_config_line() {
  # A line appended under another [section] would only apply to that section.
  if [[ "$(get_last_section "$BOOT_CONFIG")" != "[all]" ]]; then
    printf '\n[all]\n' >>"$BOOT_CONFIG"
  fi

  printf '%s\n' "$1" >>"$BOOT_CONFIG"
}

enable_usb_max_current() {
  if [[ "$SHOULD_ENABLE_USB_MAX_CURRENT" != true ]]; then
    log_skip "USB current limit left alone (SHOULD_ENABLE_USB_MAX_CURRENT=false)"
    return 0
  fi

  if grep -qx "$USB_MAX_CURRENT=1" "$BOOT_CONFIG"; then
    log_skip "$USB_MAX_CURRENT=1 already in $BOOT_CONFIG"
    return 0
  fi

  log_step "$USB_MAX_CURRENT=1 in $BOOT_CONFIG"
  set_boot_config "$USB_MAX_CURRENT" 1
  request_reboot "$USB_MAX_CURRENT changed in $BOOT_CONFIG"
}

# The line is this module's: false takes it out again, so the setting can be tried and undone.
set_pcie_gen3() {
  local has_line

  has_line="$(to_bool grep -qxF "$PCIE_GEN3_LINE" "$BOOT_CONFIG")"

  if [[ "$has_line" == "$SHOULD_ENABLE_PCIE_GEN3" ]]; then
    log_skip "PCIe Gen 3 unchanged (SHOULD_ENABLE_PCIE_GEN3=$SHOULD_ENABLE_PCIE_GEN3)"
    return 0
  fi

  if [[ "$SHOULD_ENABLE_PCIE_GEN3" == true ]]; then
    log_step "$PCIE_GEN3_LINE in $BOOT_CONFIG"
    append_boot_config_line "$PCIE_GEN3_LINE"
  else
    log_step "remove $PCIE_GEN3_LINE from $BOOT_CONFIG"
    sed -i "/^$PCIE_GEN3_LINE\$/d" "$BOOT_CONFIG"
  fi

  request_reboot "PCIe link speed changed in $BOOT_CONFIG"
}

main() {
  load_config
  assert_root

  if [[ ! -f "$BOOT_CONFIG" ]]; then
    die "$BOOT_CONFIG not found"
  fi

  enable_usb_max_current
  set_pcie_gen3
}

main
