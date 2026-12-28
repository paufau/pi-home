#!/usr/bin/env bash
# The Immich app from the CasaOS store, shared by the immich and verify modules.
# Volumes are lines of "<host path> <container path>".

# Names from the store's compose file.
IMMICH_CONTAINER=immich-server
IMMICH_UPLOAD_TARGET=/usr/src/app/upload

get_immich_upload_dir() { echo "$DATA_DIR/$IMMICH_UPLOAD_DIR"; }

# The volumes the app must have: the upload folder, and each external folder at its own path.
get_immich_volumes() {
  local external_dir

  echo "$(get_immich_upload_dir) $IMMICH_UPLOAD_TARGET"

  for external_dir in $IMMICH_EXTERNAL_DIRS; do
    echo "$DATA_DIR/$external_dir $DATA_DIR/$external_dir"
  done
}

get_immich_mounts() { get_container_mounts "$IMMICH_CONTAINER"; }
