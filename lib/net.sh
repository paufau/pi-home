#!/usr/bin/env bash
# Network interface addresses, Tailscale state.

# get_iface_addr <iface>: its first IPv4 address without the prefix length; empty if it has none.
get_iface_addr() {
  ip -4 -o addr show dev "$1" | awk '{ sub(/\/.*/, "", $4); print $4; exit }'
}

is_tailscale_connected() {
  tailscale status --peers=false --json 2>/dev/null | grep -q '"BackendState": *"Running"'
}
