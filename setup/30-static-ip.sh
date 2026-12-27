#!/usr/bin/env bash
# Changes nothing: the address is reserved in the ISP router. Reports what to reserve.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

get_iface_mac() { cat "/sys/class/net/$1/address"; }

main() {
  local mac current_addr

  load_config
  assert_var_set LAN_IFACE LAN_ADDR

  if [[ ! -e "/sys/class/net/$LAN_IFACE" ]]; then
    die "interface $LAN_IFACE not found"
  fi

  mac="$(get_iface_mac "$LAN_IFACE")"
  current_addr="$(get_iface_addr "$LAN_IFACE")"

  if [[ "$current_addr" == "$LAN_ADDR" ]]; then
    log_skip "$LAN_IFACE already has $LAN_ADDR (keep it reserved for $mac in the ISP router)"
    return 0
  fi

  log_warn "$LAN_IFACE has ${current_addr:-no address}, expected $LAN_ADDR"
  log_warn "in the ISP router's DHCP settings, reserve $LAN_ADDR for MAC $mac"
  log_warn "then renew the lease: sudo nmcli device reapply $LAN_IFACE (or reboot)"
}

main
