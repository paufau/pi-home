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

# The volumes the app has now; nothing if there is no such container.
get_immich_mounts() {
  docker container inspect -f '{{range .Mounts}}{{.Source}} {{.Destination}}{{"\n"}}{{end}}' "$IMMICH_CONTAINER" 2>/dev/null || true
}

# has_mount <mounts> <host path> <container path>
has_mount() { grep -qxF "$2 $3" <<<"$1"; }

# get_mount_source <mounts> <container path>: the host path mounted there; empty if nothing is.
get_mount_source() { awk -v target="$2" '$2 == target { print $1 }' <<<"$1"; }
