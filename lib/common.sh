#!/usr/bin/env bash
# Entry point for every module: strict mode, all helpers, config loading.
set -euo pipefail

LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$LIB_DIR")"

# shellcheck disable=SC1090
for helper in log assert fs state disk net data docker immich qbittorrent telegram automations music; do source "$LIB_DIR/$helper.sh"; done
unset helper

# load_env_file <file>: read NAME=value lines literally. Unlike `source`, nothing in a value is
# expanded or executed, so a value may contain $, #, backticks and spaces. A value may be wrapped
# in one pair of quotes. Comments are whole lines starting with #.
load_env_file() {
  local file=$1 line name value
  local assignment='^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)=(.*)$'
  local double_quoted='^"(.*)"$'
  local single_quoted="^'(.*)'\$"

  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ ! "$line" =~ $assignment ]]; then
      continue
    fi

    name="${BASH_REMATCH[1]}"
    value="${BASH_REMATCH[2]}"
    value="${value%"${value##*[![:space:]]}"}" # trim trailing whitespace

    if [[ "$value" =~ $double_quoted || "$value" =~ $single_quoted ]]; then
      value="${BASH_REMATCH[1]}"
    fi

    printf -v "$name" '%s' "$value"
  done <"$file"
}

# get_env_names <file>: the variable names a .env file assigns.
get_env_names() {
  sed -nE 's/^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)=.*/\1/p' "$1"
}

# Every variable in .env.example must also be in .env, so a missing one is reported by name
# instead of as an "unbound variable" halfway through a module.
# SHOULD_* must be exactly true or false: "yes" would otherwise silently count as false.
assert_env_complete() {
  local name

  for name in $(get_env_names "$ROOT_DIR/.env.example"); do
    if [[ -z "${!name+set}" ]]; then
      die "$name is missing from .env (see .env.example)"
    fi

    if [[ "$name" == SHOULD_* ]]; then
      assert_one_of "$name" true false
    fi
  done
}

# Settings that may be left out of .env: a missing one is empty, which switches its feature off.
# A missing SHOULD_* flag is false.
OPTIONAL_SETTINGS=(
  IMMICH_UPLOAD_DIR IMMICH_EXTERNAL_DIRS
  SAMBA_SHARE SAMBA_PASSWORD
  SHOULD_ADVERTISE_EXIT_NODE TAILSCALE_ADVERTISE_ROUTES
  SHOULD_ENABLE_PCIE_GEN3
  QBITTORRENT_PORT QBITTORRENT_DOWNLOAD_DIR QBITTORRENT_USER QBITTORRENT_PASSWORD
  N8N_PORT TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID
  YOUTUBE_CLIENT_ID YOUTUBE_CLIENT_SECRET MUSIC_SYNC_DIR MUSIC_LOG_LEVEL
)

set_optional_defaults() {
  local name value

  for name in "${OPTIONAL_SETTINGS[@]}"; do
    value=""

    if [[ "$name" == SHOULD_* ]]; then
      value=false
    fi

    printf -v "$name" '%s' "$value"
  done
}

# .env is the only config file. It is parsed, never executed.
# Plain shell variables on purpose: not exported, so the Tailscale key does not leak into child processes.
load_config() {
  if [[ ! -f "$ROOT_DIR/.env" ]]; then
    die ".env not found: cp .env.example .env and fill it in"
  fi

  set_optional_defaults
  load_env_file "$ROOT_DIR/.env"
  assert_env_complete
}

# to_bool <command...>: prints "true" or "false", to keep a check's result in a named variable:
#   is_on_ssd="$(to_bool is_root_on_disk "$ssd_disk")"
to_bool() {
  if "$@"; then
    echo true
  else
    echo false
  fi
}

has_command() { command -v "$1" >/dev/null; }

# print_step <text>: one numbered step for the owner to do by hand.
step_number=0

print_step() {
  step_number=$((step_number + 1))
  log_warn "$step_number. $*"
}

# Never stop to ask: keep the existing version of a changed config file.
run_apt_get() {
  DEBIAN_FRONTEND=noninteractive apt-get -y \
    -o Dpkg::Options::=--force-confdef \
    -o Dpkg::Options::=--force-confold \
    "$@"
}

install_packages() { run_apt_get install "$@"; }

# install_missing_packages <name...>: for packages named after the command they bring.
install_missing_packages() {
  local name

  for name in "$@"; do
    if ! has_command "$name"; then
      install_packages "$name"
    fi
  done
}

# run_installer <url> <args...>: download an install script and run it with bash.
run_installer() {
  local url=$1 installer
  shift

  installer="$(mktemp)"
  download_file "$url" "$installer"
  bash "$installer" "$@"
  rm -f "$installer"
}
