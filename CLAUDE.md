# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Bash scripts that provision a Raspberry Pi 5 (Raspberry Pi OS Lite, Debian 13 trixie) as the home server: move the system from the first-boot drive to an SSD, raise the USB current limit, install Tailscale and CasaOS, create the data folders. `README.md` has the module table and the deployment steps.

The repository has the same layout, helpers and conventions as its sibling `../pi-router` (the Wi-Fi router Pi). `lib/log.sh`, `lib/fs.sh`, `lib/state.sh`, the NetworkManager part of `lib/net.sh`, `setup.sh`, `devtools/` and `.githooks/` started as copies from there; keep shared helpers in step when changing one.

The scripts run on the Pi as root. They cannot be run on the development Mac: they call `apt-get`, `lsblk`, `findmnt`, `rpi-eeprom-config`, `vcgencmd`, `systemctl`, `nmcli`.

## Commands

```bash
devtools/format.sh            # format all shell scripts in place
devtools/format.sh --check    # report only; exit 1 if anything is unformatted (the pre-commit hook runs this)
bash -n <file>                # syntax check, the only check available off the Pi

# On the Pi:
sudo ./setup.sh                      # every module, in order
sudo ./setup.sh tailscale casaos     # only modules whose file name contains these words
sudo ./setup.sh --tailscale --casaos # the same; a leading -- is ignored
./setup.sh --list
sudo ./setup.sh verify               # read-only health check, changes nothing
```

`devtools/format.sh` needs `shfmt` (`brew install shfmt`). The pre-commit hook lives in `.githooks/` and is enabled per clone with `git config core.hooksPath .githooks`.

There is no test suite. `setup/90-verify.sh` is the closest thing: a read-only set of checks against a configured Pi.

The owner has run the modules on their Pi (NVMe SSD) and `verify` passed there, except for the address check. `70-static-ip.sh` was rewritten after that run; `65-samba.sh`, `64-qbittorrent.sh`, `66-automations.sh`, the helpers and the flows in `automations/n8n` and `67-music.sh` were added after it. Treat all of these as unverified on a device until the owner confirms a run. The flow JSON was written by hand, not exported from n8n.

## Architecture

`setup.sh` is a dispatcher: it selects files from `setup/` by substring and runs each one as a separate `bash` process with stdin closed. Modules share no state through it, so every module is runnable alone and starts the same way: source `lib/common.sh`, then `load_config` and `assert_root` inside `main`.

`lib/common.sh` turns on `set -euo pipefail`, sources the other helper files (`log`, `assert`, `fs`, `state`, `disk`, `net`, `data`, `docker`, `immich`, `qbittorrent`, `telegram`, `automations`, `music`) and defines `load_config`. Config is one file: `.env` (gitignored, copied from `.env.example`). `load_env_file` parses it line by line and never executes it, so values are literal and a comment must be on its own line. `load_config` stops if `.env` is missing or lacks a variable that `.env.example` has, so a new setting must be added to `.env.example`. The exception is `OPTIONAL_SETTINGS` (Immich, Samba, Tailscale routing, PCIe, qBittorrent, automations, music): a missing one counts as empty, or `false` for a `SHOULD_*` flag, which switches the feature off. It also stops if a `SHOULD_*` flag is anything but `true` or `false`. The variables are deliberately not exported.

Things that span several files:

- **Idempotent re-runs.** Every module must be safe to run again on a working Pi: check the current state first, `log_skip` and return when it already matches.
- **Reboot gate and SSD gate.** `10-power.sh` and `20-ssd-boot.sh` call `request_reboot` (marker in `/run`, so the reboot clears it). `assert_system_settled` (`lib/assert.sh`) stops `40-tailscale.sh`, `50-casaos.sh`, `60-data-dirs.sh`, `62-immich.sh`, `64-qbittorrent.sh`, `65-samba.sh`, `66-automations.sh` and `67-music.sh` while a reboot is pending or while the root filesystem is not on `SSD_DEVICE`. Without it a full run would install the services on the drive that is about to be removed. Any new module that installs software or writes data calls it too.
- **Module order matters.** `power` runs before `ssd-boot` so the clone carries the `config.txt` change. Everything that installs software comes after `ssd-boot`. `70-static-ip.sh` runs after everything else that changes the system, because re-addressing `eth0` drops the SSH session the run usually comes in on.
- **The clone is the only destructive step.** `20-ssd-boot.sh` refuses when the SSD has a mounted partition, and when it has any partition unless `SHOULD_WIPE_SSD=true`. `rpi-clone` is called with `-U` because the dispatcher closes stdin, so it cannot ask. Keep both guards.
- **The boot order is staged, not written.** `rpi-eeprom-config --apply` takes effect during the next boot. Until then `rpi-eeprom-config` still prints the old value, so a re-run before the reboot applies it again; that is harmless.
- **The static address is set the way `pi-router` sets its WAN address.** `apply_con_settings` (`lib/net.sh`, copied from `pi-router`) snapshots the connection's stored settings before and after `nmcli con mod` and only runs `nmcli con up` if they differ or the connection is down, so a re-run does not drop the network.
- **Interrupted runs are finished by the next run.** A step that needs a follow-up calls `mark_pending` before it changes anything and `clear_pending` after the follow-up succeeds (`lib/state.sh`, markers in `/var/lib/pi-home`). `apply_con_settings` does this; `verify` fails while a marker is left. Use the same pattern for any new change-then-apply step.
- **Immich is a CasaOS app and the scripts do not change it:** containers from a compose file of our own show up in CasaOS as legacy apps, which the owner does not want. `62-immich.sh` creates the folders, copies existing uploads into the new folder (stopping the server container first; CasaOS starts it again when the volumes are saved) and prints the volumes to set by hand; `verify` checks the same list (`get_immich_volumes` in `lib/immich.sh`). The container name and upload path there come from the store's compose file. The owner wants the printed steps and the README steps bare: no explanations.
- **qBittorrent is a CasaOS app too.** What lives in the app's CasaOS settings (the port, the volume) is only checked and printed as steps by `64-qbittorrent.sh`; what lives in qBittorrent itself (download folder, the command run when a torrent finishes) is set through its API, compared first as one JSON object (`get_wanted_qbittorrent_preferences` in `lib/qbittorrent.sh`). The Web UI answers 401 when the port in the address is not the port it listens on, so the container port, `WEBUI_PORTS` and the published port must all be `QBITTORRENT_PORT`.
- **n8n holds no secrets and no logic.** Flows (`automations/n8n/flows`) only call helpers (`automations/n8n/helpers`) over SSH; the helpers source `lib/common.sh` and read `.env` as `DATA_OWNER`, without root. The key `66-automations.sh` creates is tied to `automations/n8n/run.sh` with `command=` and `restrict` in `authorized_keys`: `run.sh` takes the first word as the helper name and passes the rest as one argument, never through a shell. A new flow step is a new helper there; keep that property. `66-automations.sh` imports the SSH credential and the flows with the n8n server CLI inside the container (`import:credentials`, `import:workflow`, `publish:workflow`) and remembers a hash of each, so a flow is re-imported, replacing edits made in the n8n editor, only when its file changes. The ids in the flow files (`pi-home-*`) are what makes an import replace instead of duplicate.
- **The music sync reads the list with a login and downloads without one.** The "Liked music" playlist (`LM`) comes from the YouTube Data API with a read-only refresh token, which `67-music.sh` gets through the device login and stores for `DATA_OWNER`; `sync-music.sh` gives yt-dlp only the ids. No cookies are kept on the Pi: a track that needs a login (age-restricted) is retried every night and downloaded by the owner by hand. Each sync writes the tracks it could not download and the reasons to `failed` in the state folder and reports the count and the reasons only when a track failed that had not failed in the sync before; `missing-music.sh` (the `music-missing` form) lists them with links, and the yt-dlp output of each sync stays in `logs` there. yt-dlp appends each finished track to `added` there, and the next sync moves that into the index, so a stopped sync loses nothing. yt-dlp and deno live in `/opt/pi-home/bin`, owned by `DATA_OWNER`, because yt-dlp updates itself before every sync.
- **The music folder is compared with the likes on every sync.** A liked track is downloaded when the file recorded for it (`downloaded` in the state folder: id and file name) is not in `MUSIC_SYNC_DIR` and its id is not in `skipped`, so a deleted file comes back unless the track was put on the skip list (`skip-music.sh`, the `music-skip` form). A renamed file counts as missing. The sync never deletes: removing a like removes nothing. The owner wants only failures in Telegram; `MUSIC_LOG_LEVEL=debug` adds the count of added tracks and is meant to be temporary. The flow reports only non-empty output.
- **Folders in `DATA_DIR` are made by `create_data_dir` (`lib/data.sh`)**, which gives missing parents to `DATA_OWNER` too; a root-owned parent would be read-only through the share. The Immich upload folder is the exception and stays root's.
- **Tailscale routing is compared as one route list.** An exit node is just the routes `0.0.0.0/0` and `::/0`, so `get_wanted_routes` and `get_advertised_routes` (`lib/net.sh`) both produce a sorted list and `40-tailscale.sh` calls `tailscale set` only when they differ. The current list is read from `tailscale debug prefs`. Advertising is not enough: the routes must be approved in the admin console, which the scripts cannot do or check.
- **The SMB share does not own `smb.conf`.** CasaOS also writes Samba shares, so `65-samba.sh` keeps its share in `/etc/samba/smb.pi-home.conf` and only appends an `include` line to `smb.conf`. The file opens with a second `[global]` section for `map to guest`; Samba merges it. Discovery is smbd's own mDNS registration through avahi, so no avahi service file is written. Clients behind `pi-router` only see the announcement because `pi-router` runs an mDNS reflector (`55-mdns.sh` there).
- **`verify` must finish its report.** `check` runs its command in the current shell, so a check must be a predicate that returns false, never a function that calls `die`.

## Code conventions

These were set by the owner and are enforced by review, and partly by `devtools/format.sh`.

- **Naming.** A function that returns a value starts with `get_` (or `to_` for a conversion). A predicate starts with `is_`, `has_` or `does_`. A function that acts starts with a verb (`write_file`, `set_boot_order`, `create_data_dir`). Boolean variables start with `is_`, `has_`, `have_` or `should_` and hold the strings `true`/`false`; this includes config variables such as `SHOULD_WIPE_SSD`.
- **Named conditions.** Store the result of a non-trivial condition in a named variable before testing it. `to_bool <command...>` exists for this: `has_key="$(to_bool grep -q "^$key=" "$BOOT_CONFIG")"`.
- **Early return over nesting.** Check the "nothing to do" case first, `log_skip`, `return 0`, then do the work unindented. Use explicit `return 0`, because a bare `return` passes on the last status and trips `set -e`.
- **Module shape.** Small named functions plus a `main` at the bottom that reads as a table of contents.
- **Helpers.** Output goes through `log_step` / `log_skip` / `log_warn` / `die`; preconditions through `assert_*`. Put a helper in `lib/` only when more than one module uses it.
- **`if` formatting.** The body never sits on the `if` line, and an `if` block has an empty line before and after it unless it opens or closes the enclosing block. `devtools/format.sh` adds the empty lines and reports one-line `if` statements, but does not rewrite those. `then` stays on the `if` line (shfmt requires it).
- **Secrets.** The Tailscale auth key is passed as `--auth-key=file:<path>` from a root-only temporary file, the Samba and qBittorrent passwords go to `smbpasswd -s` and `curl` on stdin, the Telegram address (it contains the token) and the Google client secret and tokens (`to_curl_option`) go to `curl -K -` on stdin; none is ever an argument value. Samba stores the password hashed, so a hash of the last applied one is kept in the state directory (`remember_secret`).
- **Under `set -e`,** do not write `[[ cond ]] && action` as a statement; use `if`.

## Repository conventions

- Do not commit unless the user asks.
- `README.md` is in English and describes only the current setup: no history, no notes about what used to be configured.
