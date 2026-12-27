#!/usr/bin/env bash
# Creates the folders in $DATA_DIR.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# An existing folder keeps its owner and mode.
create_data_dir() {
  local path=$1

  if [[ -d "$path" ]]; then
    log_skip "$path exists"
    return 0
  fi

  log_step "create $path"
  install -d -o "$DATA_OWNER" -g "$DATA_OWNER" "$path"
}

main() {
  local subdir

  load_config
  assert_root
  assert_var_set DATA_DIR DATA_SUBDIRS DATA_OWNER
  assert_system_settled
  assert_data_dir_ready

  mkdir -p "$DATA_DIR"

  for subdir in $DATA_SUBDIRS; do
    create_data_dir "$DATA_DIR/$subdir"
  done
}

main
