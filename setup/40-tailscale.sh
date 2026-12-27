#!/usr/bin/env bash
# Installs Tailscale and joins the tailnet.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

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

main() {
  load_config
  assert_root
  assert_system_settled

  install_tailscale
  connect_tailscale
}

main
