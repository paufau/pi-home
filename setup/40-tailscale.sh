#!/usr/bin/env bash
# Installs Tailscale and joins the tailnet.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

FORWARDING_FILE=/etc/sysctl.d/99-tailscale-forward.conf

install_tailscale() {
  if has_command tailscale; then
    log_skip "Tailscale already installed"
    return 0
  fi

  log_step "install Tailscale"
  run_installer https://tailscale.com/install.sh
}

# The key goes through a root-only file (mktemp), so it never shows up in the process list.
connect_with_authkey() {
  local key_file
  key_file="$(mktemp)"
  printf '%s\n' "$TAILSCALE_AUTHKEY" >"$key_file"

  if ! tailscale up --auth-key="file:$key_file"; then
    rm -f "$key_file"
    die "tailscale up failed (is TAILSCALE_AUTHKEY still valid?)"
  fi

  rm -f "$key_file"
}

connect_tailscale() {
  if is_tailscale_connected; then
    log_skip "Tailscale already connected"
    return 0
  fi

  systemctl enable --now tailscaled >/dev/null

  if [[ -n "$TAILSCALE_AUTHKEY" ]]; then
    log_step "tailscale up (auth key)"
    connect_with_authkey
    return 0
  fi

  log_step "tailscale up: open the link below in a browser to log in"
  tailscale up
}

# Routing other machines' traffic needs forwarding. Docker turns the IPv4 one on too, but only while it runs.
enable_forwarding() {
  write_file "$FORWARDING_FILE" "net.ipv4.ip_forward=1
net.ipv6.conf.all.forwarding=1"
  sysctl -q -p "$FORWARDING_FILE"
}

advertise_routes() {
  local wanted_routes
  wanted_routes="$(get_wanted_routes)"

  if [[ "$(get_advertised_routes)" == "$wanted_routes" ]]; then
    log_skip "advertised routes unchanged (${wanted_routes:-none})"
    return 0
  fi

  if [[ -n "$wanted_routes" ]]; then
    enable_forwarding
  fi

  log_step "advertise routes: ${wanted_routes:-none}"
  tailscale set \
    --advertise-exit-node="$SHOULD_ADVERTISE_EXIT_NODE" \
    --advertise-routes="$(to_route_list "$TAILSCALE_ADVERTISE_ROUTES")"

  if [[ -n "$wanted_routes" ]]; then
    log_warn "Tailscale admin console: Machines > this machine > Edit route settings > approve"
  fi
}

main() {
  load_config
  assert_root
  assert_system_settled

  install_tailscale
  connect_tailscale
  advertise_routes
}

main
