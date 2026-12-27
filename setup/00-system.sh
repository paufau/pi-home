#!/usr/bin/env bash
# Packages, timezone, locale.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

update_packages() {
  log_step "apt update"
  run_apt_get update

  if [[ "$SHOULD_UPGRADE_SYSTEM" != true ]]; then
    log_skip "full-upgrade disabled (SHOULD_UPGRADE_SYSTEM=false)"
    return 0
  fi

  log_step "apt full-upgrade"
  run_apt_get full-upgrade
}

set_timezone() {
  log_step "timezone $TIMEZONE"
  timedatectl set-timezone "$TIMEZONE"
}

set_locale() {
  local current_locale

  if ! has_command raspi-config; then
    log_warn "raspi-config not found: set the locale ($LOCALE) by hand"
    return 0
  fi

  current_locale="$(get_file_var /etc/default/locale LANG)"

  if [[ "$current_locale" == "$LOCALE" ]]; then
    log_skip "locale already $LOCALE"
    return 0
  fi

  log_step "locale $LOCALE"
  raspi-config nonint do_change_locale "$LOCALE"
}

warn_if_reboot_required() {
  local reboot_reason
  reboot_reason="$(get_reboot_reason)"

  if [[ -z "$reboot_reason" ]]; then
    return 0
  fi

  log_warn "reboot before running the other modules: $reboot_reason"
}

main() {
  load_config
  assert_root
  assert_var_set TIMEZONE LOCALE

  update_packages
  install_packages curl ca-certificates
  set_timezone
  set_locale
  warn_if_reboot_required
}

main
