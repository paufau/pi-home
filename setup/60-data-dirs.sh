#!/usr/bin/env bash
# Creates the folders in $DATA_DIR.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

main() {
  local subdir

  load_config
  assert_root
  assert_var_set DATA_DIR DATA_SUBDIRS DATA_OWNER
  assert_system_settled
  assert_data_dir_ready

  for subdir in $DATA_SUBDIRS; do
    create_data_dir "$DATA_DIR/$subdir"
  done
}

main
