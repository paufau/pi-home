#!/usr/bin/env bash
# Installs CasaOS. Its installer also installs Docker.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

is_casaos_installed() { systemctl cat casaos.service >/dev/null 2>&1; }

main() {
  load_config
  assert_root
  assert_system_settled

  if is_casaos_installed; then
    log_skip "CasaOS already installed"
    return 0
  fi

  log_step "install CasaOS"
  run_installer https://get.casaos.io
}

main
