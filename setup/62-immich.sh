#!/usr/bin/env bash
# Creates the Immich folders in $DATA_DIR and prints the volumes to set in the CasaOS app.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

step_number=0

print_step() {
  step_number=$((step_number + 1))
  log_warn "$step_number. $*"
}

is_dir_empty() { [[ -z "$(ls -A "$1" 2>/dev/null)" ]]; }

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

# get_missing_volumes <mounts>: the wanted volumes the app does not have, in the same format.
get_missing_volumes() {
  local mounts=$1 host_path container_path

  while read -r host_path container_path; do
    if ! has_mount "$mounts" "$host_path" "$container_path"; then
      echo "$host_path $container_path"
    fi
  done < <(get_immich_volumes)
}

# print_move_steps <mounts>: Immich does not start on a folder that lacks the files it already knows.
print_move_steps() {
  local current_dir upload_dir
  current_dir="$(get_mount_source "$1" "$IMMICH_UPLOAD_TARGET")"
  upload_dir="$(get_immich_upload_dir)"

  if [[ -z "$current_dir" || "$current_dir" == "$upload_dir" ]]; then
    return 0
  fi

  if is_dir_empty "$current_dir" || ! is_dir_empty "$upload_dir"; then
    return 0
  fi

  print_step "CasaOS: Immich > Stop"
  print_step "sudo rsync -a $current_dir/ $upload_dir/"
}

print_steps() {
  local mounts=$1 missing_volumes=$2 host_path container_path

  if [[ -z "$mounts" ]]; then
    log_warn "no container $IMMICH_CONTAINER: Immich is not installed"
    print_step "CasaOS: App Store > Immich > Install > settings icon > $IMMICH_CONTAINER > Volumes"
  else
    print_move_steps "$mounts"
    print_step "CasaOS: Immich > Settings > $IMMICH_CONTAINER > Volumes"
  fi

  while read -r host_path container_path; do
    print_step "Volume: host $host_path, container $container_path"
  done <<<"$missing_volumes"

  print_step "Save"
  print_step "sudo ./setup.sh immich"
}

report_volumes() {
  local mounts missing_volumes
  mounts="$(get_immich_mounts)"
  missing_volumes="$(get_missing_volumes "$mounts")"

  if [[ -z "$missing_volumes" ]]; then
    log_skip "Immich volumes already set"
    return 0
  fi

  print_steps "$mounts" "$missing_volumes"
}

main() {
  load_config
  assert_root

  if [[ -z "$IMMICH_UPLOAD_DIR" ]]; then
    log_skip "no Immich (IMMICH_UPLOAD_DIR is empty)"
    return 0
  fi

  assert_var_set DATA_DIR DATA_OWNER
  assert_system_settled
  assert_data_dir_ready

  if ! has_command docker; then
    die "docker not found: run the casaos module first"
  fi

  create_folders
  report_volumes
}

main
