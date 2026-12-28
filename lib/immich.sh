#!/usr/bin/env bash
# Immich paths and state, shared by the immich and verify modules.

IMMICH_DIR=/opt/immich
IMMICH_ENV="$IMMICH_DIR/.env"

get_immich_upload_dir() { echo "$DATA_DIR/$IMMICH_UPLOAD_DIR"; }

run_immich_compose() { docker compose --project-directory "$IMMICH_DIR" "$@"; }

# is_immich_service_running <service>: a service of this compose project, not any container of that name.
is_immich_service_running() {
  run_immich_compose ps --status running -q "$1" 2>/dev/null | grep -q .
}

is_immich_running() {
  is_immich_service_running immich-server && is_immich_service_running database
}
