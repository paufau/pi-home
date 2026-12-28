#!/usr/bin/env bash
# Immich from its official docker compose file, with uploads and external libraries in $DATA_DIR.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

IMMICH_RELEASE_URL=https://github.com/immich-app/immich/releases/latest/download
IMMICH_COMPOSE="$IMMICH_DIR/docker-compose.yml"
IMMICH_EXAMPLE_ENV="$IMMICH_DIR/example.env"
IMMICH_OVERRIDE="$IMMICH_DIR/docker-compose.override.yml"
# The name the compose file gives the server container.
IMMICH_SERVER_CONTAINER=immich_server
IMMICH_RECREATE=immich-recreate
IMMICH_PULL=immich-pull

get_random_password() { od -An -N16 -tx1 /dev/urandom | tr -d ' \n'; }

# get_container_project_dir <container>: the compose project directory it was created from; empty if there is no such container.
get_container_project_dir() {
  docker container inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$1" 2>/dev/null || true
}

# For example one installed from the CasaOS store: it holds the same container names and port.
assert_no_other_immich() {
  local project_dir
  project_dir="$(get_container_project_dir "$IMMICH_SERVER_CONTAINER")"

  if [[ -n "$project_dir" && "$project_dir" != "$IMMICH_DIR" ]]; then
    die "another Immich is installed (from $project_dir): uninstall it first"
  fi
}

# Downloaded once: an upgrade is deliberate.
download_compose_files() {
  if [[ -f "$IMMICH_COMPOSE" && -f "$IMMICH_EXAMPLE_ENV" ]]; then
    return 0
  fi

  log_step "download the Immich compose file"
  mark_pending "$IMMICH_RECREATE"
  mark_pending "$IMMICH_PULL"
  mkdir -p "$IMMICH_DIR"
  download_file "$IMMICH_RELEASE_URL/example.env" "$IMMICH_EXAMPLE_ENV"
  download_file "$IMMICH_RELEASE_URL/docker-compose.yml" "$IMMICH_COMPOSE"
}

# Postgres is initialised with the password, so it is generated once and then read back.
get_db_password() {
  local db_password
  db_password="$(get_file_var "$IMMICH_ENV" DB_PASSWORD)"
  echo "${db_password:-$(get_random_password)}"
}

# The release's own example.env with the four values this setup owns replaced.
get_immich_env() {
  grep -vE '^(UPLOAD_LOCATION|DB_DATA_LOCATION|TZ|DB_PASSWORD)=' "$IMMICH_EXAMPLE_ENV"
  printf '%s\n' \
    "UPLOAD_LOCATION=$(get_immich_upload_dir)" \
    "DB_DATA_LOCATION=$IMMICH_DIR/postgres" \
    "TZ=$TIMEZONE" \
    "DB_PASSWORD=$(get_db_password)"
}

# Each external folder is mounted read-only at the same path it has on the Pi.
get_compose_override() {
  local external_dir path

  if [[ -z "$IMMICH_EXTERNAL_DIRS" ]]; then
    echo "services: {}"
    return 0
  fi

  printf '%s\n' "services:" "  immich-server:" "    volumes:"

  for external_dir in $IMMICH_EXTERNAL_DIRS; do
    path="$DATA_DIR/$external_dir"
    printf '      - "%s:%s:ro"\n' "$path" "$path"
  done
}

# write_config_file <path> <content>: root-only, and a change means the containers have to be recreated.
write_config_file() {
  local path=$1 content=$2

  if has_file_content "$path" "$content"; then
    return 0
  fi

  mark_pending "$IMMICH_RECREATE"
  (
    umask 077
    write_file "$path" "$content"
  )
}

# The upload folder itself stays root's, so its contents cannot be renamed through the share.
create_folders() {
  local upload_dir external_dir
  upload_dir="$(get_immich_upload_dir)"

  create_data_dir "$(dirname "$upload_dir")"
  mkdir -p "$upload_dir"

  for external_dir in $IMMICH_EXTERNAL_DIRS; do
    create_data_dir "$DATA_DIR/$external_dir"
  done
}

# A moving tag such as v4 is only fetched again by an explicit pull.
pull_if_downloaded() {
  if ! is_pending "$IMMICH_PULL"; then
    return 0
  fi

  log_step "pull the Immich images"
  run_immich_compose pull
  clear_pending "$IMMICH_PULL"
}

start_if_config_changed() {
  if ! is_pending "$IMMICH_RECREATE" && is_immich_running; then
    log_skip "Immich unchanged"
    return 0
  fi

  log_step "start Immich (uploads in $(get_immich_upload_dir))"
  run_immich_compose up -d --remove-orphans
  clear_pending "$IMMICH_RECREATE"
}

main() {
  load_config
  assert_root

  if [[ -z "$IMMICH_UPLOAD_DIR" ]]; then
    log_skip "no Immich (IMMICH_UPLOAD_DIR is empty)"
    return 0
  fi

  assert_var_set DATA_DIR DATA_OWNER TIMEZONE
  assert_system_settled
  assert_data_dir_ready

  if ! docker compose version >/dev/null 2>&1; then
    die "docker compose not found: run the casaos module first"
  fi

  assert_no_other_immich
  download_compose_files
  create_folders
  write_config_file "$IMMICH_ENV" "$(get_immich_env)"
  write_config_file "$IMMICH_OVERRIDE" "$(get_compose_override)"
  pull_if_downloaded
  start_if_config_changed
}

main
