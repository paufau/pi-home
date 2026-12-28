#!/usr/bin/env bash
# Preconditions: each assert_* stops the module when it does not hold.

assert_root() {
  if [[ $EUID -ne 0 ]]; then
    die "run as root (sudo)"
  fi
}

# assert_var_set <NAME...>
assert_var_set() {
  local name
  for name in "$@"; do
    if [[ -z "${!name:-}" ]]; then
      die "$name is not set (put it in .env, see .env.example)"
    fi
  done
}

# assert_one_of <NAME> <allowed...>
assert_one_of() {
  local name=$1 allowed
  shift
  for allowed in "$@"; do
    if [[ "${!name:-}" == "$allowed" ]]; then
      return 0
    fi
  done
  die "$name must be one of: $*"
}

assert_no_reboot_pending() {
  local reboot_reason
  reboot_reason="$(get_reboot_reason)"

  if [[ -n "$reboot_reason" ]]; then
    die "reboot first ($reboot_reason), then run this again"
  fi
}

# Keeps software off the drive that is about to be removed. Always holds when SSD_DEVICE is empty.
assert_running_from_ssd() {
  local ssd_disk

  if [[ -z "$SSD_DEVICE" ]]; then
    return 0
  fi

  ssd_disk="$(get_disk "$SSD_DEVICE")"

  if ! is_root_on_disk "$ssd_disk"; then
    die "the system runs from $(get_root_disk), not from $ssd_disk: finish the ssd-boot module first"
  fi
}

assert_system_settled() {
  assert_no_reboot_pending
  assert_running_from_ssd
}
