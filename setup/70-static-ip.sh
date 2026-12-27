#!/usr/bin/env bash
# Address of $LAN_IFACE. Runs after everything else that changes the system: changing the address
# drops an SSH session that came in over it, and with it the rest of the run.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

configure_static_lan() {
  local con=$1
  log_step "$LAN_IFACE ($con): static $LAN_ADDR via $LAN_GATEWAY"
  apply_con_settings "$con" \
    ipv4.method manual \
    ipv4.addresses "$LAN_ADDR" \
    ipv4.gateway "$LAN_GATEWAY" \
    ipv4.dns "$LAN_DNS"
}

configure_dhcp_lan() {
  local con=$1
  log_step "$LAN_IFACE ($con): DHCP"
  apply_con_settings "$con" \
    ipv4.method auto \
    ipv4.addresses "" \
    ipv4.gateway "" \
    ipv4.dns ""
}

main() {
  load_config
  assert_root
  assert_one_of LAN_MODE static dhcp

  local lan_con
  lan_con="$(get_con_on_iface "$LAN_IFACE")"

  if [[ -z "$lan_con" ]]; then
    die "no active NetworkManager connection on $LAN_IFACE (cable plugged in?)"
  fi

  if [[ "$LAN_MODE" == dhcp ]]; then
    configure_dhcp_lan "$lan_con"
    return 0
  fi

  assert_var_set LAN_ADDR LAN_GATEWAY LAN_DNS
  configure_static_lan "$lan_con"
}

main
