#!/usr/bin/env bash
# The data directory: what must hold before anything is written to it, and how folders in it are made.

# Nothing may land on the root disk by mistake, and the owner of the folders must exist.
assert_data_dir_ready() {
  if ! id -u "$DATA_OWNER" >/dev/null 2>&1; then
    die "user $DATA_OWNER does not exist (DATA_OWNER)"
  fi

  if [[ "$SHOULD_REQUIRE_DATA_MOUNT" == true ]] && ! mountpoint -q "$DATA_DIR"; then
    die "nothing is mounted at $DATA_DIR (SHOULD_REQUIRE_DATA_MOUNT=true)"
  fi

  mkdir -p "$DATA_DIR"
}

# create_data_dir <path>: a folder in $DATA_DIR owned by $DATA_OWNER, missing parents included.
# An existing folder keeps its owner and mode.
create_data_dir() {
  local path=$1

  if [[ -d "$path" ]]; then
    log_skip "$path exists"
    return 0
  fi

  create_data_dir "$(dirname "$path")"
  log_step "create $path"
  install -d -o "$DATA_OWNER" -g "$DATA_OWNER" "$path"
}
