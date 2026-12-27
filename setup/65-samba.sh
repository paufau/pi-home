#!/usr/bin/env bash
# Shares $DATA_DIR over SMB. smbd announces itself through avahi (mDNS), so the share shows up
# in Finder and in Files on iOS without typing an address.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

SAMBA_CONFIG=/etc/samba/smb.conf
SAMBA_SHARE_CONFIG=/etc/samba/smb.pi-home.conf
SAMBA_INCLUDE_LINE="include = $SAMBA_SHARE_CONFIG"
SMBD_RESTART=smbd-restart

is_share_config_included() { grep -qxF "$SAMBA_INCLUDE_LINE" "$SAMBA_CONFIG"; }

get_access_setting() {
  if [[ -z "$SAMBA_PASSWORD" ]]; then
    echo "guest ok = yes"
    return 0
  fi

  echo "valid users = $DATA_OWNER"
}

# Files written through the share belong to $DATA_OWNER whoever connects.
get_share_config() {
  printf '%s\n' \
    "[global]" \
    "map to guest = Bad User" \
    "" \
    "[$SAMBA_SHARE]" \
    "path = $DATA_DIR" \
    "read only = no" \
    "$(get_access_setting)" \
    "force user = $DATA_OWNER" \
    "create mask = 0664" \
    "directory mask = 0775" \
    "vfs objects = catia fruit streams_xattr"
}

# Own file: CasaOS also edits smb.conf.
write_share_config() {
  local share_config
  share_config="$(get_share_config)"

  if has_file_content "$SAMBA_SHARE_CONFIG" "$share_config"; then
    return 0
  fi

  mark_pending "$SMBD_RESTART"
  write_file "$SAMBA_SHARE_CONFIG" "$share_config"
}

include_share_config() {
  if is_share_config_included; then
    return 0
  fi

  mark_pending "$SMBD_RESTART"
  printf '\n%s\n' "$SAMBA_INCLUDE_LINE" >>"$SAMBA_CONFIG"
}

restart_if_config_changed() {
  if ! is_pending "$SMBD_RESTART"; then
    log_skip "share $SAMBA_SHARE unchanged"
    return 0
  fi

  if ! testparm -s >/dev/null 2>&1; then
    die "$SAMBA_CONFIG does not parse: run testparm"
  fi

  log_step "share $DATA_DIR as $SAMBA_SHARE"
  # avahi must be up first: smbd registers its mDNS service when it starts.
  systemctl enable --now avahi-daemon >/dev/null
  systemctl enable smbd >/dev/null
  systemctl restart smbd
  clear_pending "$SMBD_RESTART"
}

# Samba keeps the password hashed, so it cannot be compared; remember what was set instead.
apply_password() {
  if [[ -z "$SAMBA_PASSWORD" ]]; then
    log_skip "no password: the share is open to everyone on the network"
    return 0
  fi

  if is_secret_applied samba-password "$SAMBA_PASSWORD"; then
    log_skip "Samba password unchanged"
    return 0
  fi

  log_step "Samba password for $DATA_OWNER"
  printf '%s\n%s\n' "$SAMBA_PASSWORD" "$SAMBA_PASSWORD" | smbpasswd -s -a "$DATA_OWNER" >/dev/null
  remember_secret samba-password "$SAMBA_PASSWORD"
}

main() {
  load_config
  assert_root
  assert_var_set SAMBA_SHARE DATA_DIR DATA_OWNER
  assert_system_settled
  assert_data_dir_ready

  if [[ ! -d "$DATA_DIR" ]]; then
    die "$DATA_DIR does not exist: run the data-dirs module first"
  fi

  install_packages samba avahi-daemon
  write_share_config
  include_share_config
  restart_if_config_changed
  apply_password
}

main
