#!/usr/bin/env bash
# NetworkManager connections, Tailscale state.

# ---------- NetworkManager ----------

is_con_active() { [[ "$(nmcli -g GENERAL.STATE con show "$1" 2>/dev/null)" == activated ]]; }

# get_con_on_iface <iface>: name of the connection currently active on the interface.
get_con_on_iface() { nmcli -g GENERAL.CONNECTION dev show "$1"; }

# Stored settings only (lowercase keys): no runtime state, no last-used timestamp.
get_con_settings() {
  nmcli -s con show "$1" | grep '^[a-z0-9-]*\.' | grep -v '^connection\.timestamp'
}

# apply_con_settings <con> <property value...>: change settings, then (re)activate the connection
# only if something really changed or it is down, so re-runs do not drop live clients.
# The pending marker covers a run that changed the settings but died before activating them.
apply_con_settings() {
  local con=$1
  shift
  local settings_before settings_after
  local has_settings_changed is_already_active was_activation_pending
  local activation="activate-$con"

  was_activation_pending="$(to_bool is_pending "$activation")"
  mark_pending "$activation"

  settings_before="$(get_con_settings "$con")"
  nmcli con mod "$con" "$@"
  settings_after="$(get_con_settings "$con")"

  has_settings_changed="$(to_bool [ "$settings_before" != "$settings_after" ])"
  is_already_active="$(to_bool is_con_active "$con")"

  if [[ $has_settings_changed == false && $is_already_active == true && $was_activation_pending == false ]]; then
    clear_pending "$activation"
    log_skip "$con unchanged"
    return 0
  fi

  nmcli con up "$con"
  clear_pending "$activation"
}

# ---------- Tailscale ----------

is_tailscale_connected() {
  tailscale status --peers=false --json 2>/dev/null | grep -q '"BackendState": *"Running"'
}
