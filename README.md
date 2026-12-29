# pi-home

Scripts that set up a Raspberry Pi 5 as the home server: the system runs from an SSD, Tailscale gives remote access, and CasaOS manages the apps. They run on a clean Raspberry Pi OS install.

## Configuration

| Item | Value |
|---|---|
| Board, OS | Raspberry Pi 5, Raspberry Pi OS Lite (64-bit) on Debian 13 (trixie) |
| System drive | the SSD in `SSD_DEVICE`, cloned from the drive the Pi was first started from |
| Boot order | `BOOT_ORDER` in the bootloader EEPROM (`0xf416`: NVMe, then SD card, then USB) |
| Power | `usb_max_current_enable=1` in `/boot/firmware/config.txt` |
| `eth0` | static `192.168.100.101/24`, gateway `192.168.100.1`, DNS `8.8.8.8, 8.8.4.4` (NetworkManager) |
| Remote access | Tailscale |
| Apps | CasaOS (installs Docker), web UI on port 80 |
| Data | `/mnt/data` with `Downloads`, `Photos`, `Music`, `Files`, `Documents` |
| Photos | Immich from the CasaOS store, web UI on port 2283, uploads in `/mnt/data/Photos/Immich` |
| Network share | Samba share `data` for `/mnt/data`, announced over mDNS by avahi |
| Torrents | qBittorrent from the CasaOS store, web UI on port 8181, downloads in `/mnt/data/Downloads` |
| Music | the liked music of a YouTube Music account, copied every night to `/mnt/data/Music/YTMusic` |
| Automations | n8n from the CasaOS store, web UI on port 5678; flows and their helpers in `automations/n8n`; reports through a Telegram bot |

## Modules

Each module is one step and can be run alone, as a word or as a flag: `sudo ./setup.sh tailscale` and `sudo ./setup.sh --tailscale` are the same.

| Module | What it does |
|---|---|
| `system` | `apt update` and `full-upgrade`, timezone, locale |
| `power` | Sets `usb_max_current_enable=1`; skipped when `SHOULD_ENABLE_USB_MAX_CURRENT=false`. Sets the PCIe link to Gen 3 when `SHOULD_ENABLE_PCIE_GEN3=true` and back to Gen 2 when it is `false` |
| `ssd-boot` | Sets the bootloader boot order and clones the running system to the SSD with [rpi-clone](https://github.com/geerlingguy/rpi-clone). Skipped when `SSD_DEVICE` is empty |
| `tailscale` | Installs Tailscale and joins the tailnet. Advertises the Pi as an exit node (`SHOULD_ADVERTISE_EXIT_NODE`) and as a router for `TAILSCALE_ADVERTISE_ROUTES`; both are off by default |
| `casaos` | Installs CasaOS |
| `data-dirs` | Creates the folders in `DATA_DIR` |
| `immich` | Creates the Immich folders, copies photos Immich already holds into them, and prints the volumes to set in the CasaOS app. Skipped when `IMMICH_UPLOAD_DIR` is empty |
| `samba` | Shares `DATA_DIR` over SMB as `SAMBA_SHARE`. Open to everyone when `SAMBA_PASSWORD` is empty, otherwise `DATA_OWNER` logs in with that password. Skipped when `SAMBA_SHARE` is empty |
| `qbittorrent` | Prints the port and volume to set in the CasaOS app, then sets the download folder and the "torrent finished" command in qBittorrent. Skipped when `QBITTORRENT_PORT` is empty |
| `automations` | Creates an SSH key that may only run the helpers in `automations/n8n/helpers`, then imports that key and the flows from `automations/n8n/flows` into n8n and publishes them. Skipped when `N8N_PORT` is empty |
| `music` | Installs yt-dlp and deno, creates `MUSIC_SYNC_DIR` and logs in to YouTube through a printed link. Skipped when `YOUTUBE_CLIENT_ID` is empty |
| `static-ip` | Gives `LAN_IFACE` the static address `LAN_ADDR`, or returns it to DHCP when `LAN_MODE=dhcp` |
| `verify` | Read-only health check, changes nothing |

`tailscale`, `casaos`, `data-dirs`, `immich`, `qbittorrent`, `samba`, `automations` and `music` refuse to run while a reboot is pending or while the system still runs from a drive other than `SSD_DEVICE`, so nothing is installed on the drive that is about to be removed.

## Deploying to a new Pi

1. Flash Raspberry Pi OS Lite (64-bit, trixie) to a USB flash drive or SD card with Raspberry Pi Imager. In the Imager settings, enable SSH and set the user and the hostname (for example `pihome`). Connect the SSD and start the Pi from the flash drive.
2. On the Pi, get the scripts:

   ```bash
   sudo apt-get update && sudo apt-get install -y git
   git clone https://github.com/paufau/pi-home.git
   cd pi-home
   ```

3. Create `.env`. Check `SSD_DEVICE` against `lsblk`, and set `DATA_OWNER` and the `LAN_*` values. Pick a `LAN_ADDR` outside the ISP router's DHCP pool, so the router never hands the same address to another device:

   ```bash
   cp .env.example .env
   nano .env
   ```

4. Update the system, set the power limit and move the system to the SSD:

   ```bash
   sudo ./setup.sh system power ssd-boot
   sudo poweroff
   ```

   The clone erases the SSD. If the SSD already has partitions, the module stops; set `SHOULD_WIPE_SSD=true` to let it erase them.

5. Remove the flash drive and power the Pi on. It now runs from the SSD, and the scripts were cloned with the rest of the system. If you set `SHOULD_WIPE_SSD=true`, set it back to `false`.
6. Install the services, create the data folders, share them and set the static address:

   ```bash
   cd pi-home
   sudo ./setup.sh tailscale casaos data-dirs immich qbittorrent samba automations music static-ip
   ```

   With an empty `TAILSCALE_AUTHKEY`, the `tailscale` module prints a login link and waits until you open it.

   The `static-ip` module runs last because it changes the address of `eth0`. If you are connected over SSH on the old address, the session drops at that point and the change still completes.

7. Reconnect on the static address and check the result:

   ```bash
   cd pi-home
   sudo ./setup.sh verify
   ```

`sudo ./setup.sh` with no arguments runs every module in the same order. On a Pi that still runs from the flash drive it stops after `ssd-boot`, because the next modules wait for the system to run from the SSD. Power off, remove the flash drive, power on and run the command again.

In `.env`, write one `NAME=value` per line. Every setting from `.env.example` must be present, except the optional ones: without `IMMICH_*` the `immich` module is skipped, without `SAMBA_*` nothing is shared, without `QBITTORRENT_*` the `qbittorrent` module is skipped, without `N8N_PORT` the `automations` module is skipped, without `YOUTUBE_CLIENT_ID` the `music` module is skipped, and without the two Tailscale routing settings nothing is advertised. Values are read literally, and a comment must be on its own line.

Every module is safe to run again. A re-run with unchanged settings changes nothing and leaves `eth0` alone.

## Accessing the services

The examples use the default `LAN_ADDR` (`192.168.100.101`), the hostname `pihome` and the user `admin`; substitute your own.

| Service | At home | Away from home (Tailscale) |
|---|---|---|
| CasaOS | `http://192.168.100.101` | `http://pihome` |
| SSH | `ssh admin@192.168.100.101` | `ssh admin@pihome` |
| Immich | `http://192.168.100.101:2283` | `http://pihome:2283` |
| qBittorrent | `http://192.168.100.101:8181` | `http://pihome:8181` |
| n8n | `http://192.168.100.101:5678` | `http://pihome:5678` |
| Apps installed in CasaOS | `http://192.168.100.101:<port>` | `http://pihome:<port>` |
| Network share | `smb://192.168.100.101/data` | `smb://pihome/data` |

**One name everywhere.** `http://pihome` (`http://pihome:2283` for Immich) works on the Wi-Fi networks of `pi-router` and through Tailscale, so an app set to it needs no change when you leave home. On the Wi-Fi networks the name comes from Pi-hole (`PIHOLE_LOCAL_HOSTS` in the `pi-router` `.env`). `pihome.local` works only at home.

**At home.** The address works from any device on the ISP router's network and from the Wi-Fi networks of `pi-router`, which routes to it. `pihome.local` also works: on the Wi-Fi networks of `pi-router` it resolves because the router repeats mDNS (its `mdns` module).

**Away from home.** Install Tailscale on the phone or laptop and log in to the same account as the Pi. The Pi is then reachable by its Tailscale name, with nothing opened on the ISP router. If the name does not resolve, MagicDNS is off in the tailnet; use the address printed by `tailscale ip -4` on the Pi instead.

**CasaOS.** The first visit asks you to create the CasaOS account; there is no default password. The web UI listens on port 80. If that port was taken when CasaOS was installed, the installer chose another one: see `port` in `/etc/casaos/gateway.ini`.

**Apps.** Each app installed from CasaOS gets its own port. Open it from its tile on the CasaOS dashboard, or see the port in the app's settings there.

**Files.** The data folders are in `/mnt/data` on the Pi. In CasaOS they are under Files → Root → `mnt` → `data`.

**Network share.** `/mnt/data` is shared over SMB as `data`. On a Mac, `pihome` appears in Finder under Network; on an iPhone, in Files → Browse → Shared; nothing has to be typed. On the Wi-Fi networks of `pi-router` this needs its `mdns` module. On Windows, open `\\192.168.100.101\data` in Explorer. With an empty `SAMBA_PASSWORD`, connect as a guest; otherwise log in as `DATA_OWNER` with that password.

## Exit node and subnet router

1. `.env`: `SHOULD_ADVERTISE_EXIT_NODE=true` and/or `TAILSCALE_ADVERTISE_ROUTES=192.168.100.0/24`.
2. `sudo ./setup.sh tailscale`
3. Tailscale admin console: **Machines → pihome → Edit route settings** → approve.
4. Exit node, on the phone or laptop: Tailscale → **Exit node → pihome**.

## Torrents

1. `.env`: the `QBITTORRENT_*` settings from `.env.example`.
2. `sudo ./setup.sh qbittorrent`
3. Follow the printed steps. Repeat from step 2 until nothing is printed.

## Automations

| Flow | Start | Result |
|---|---|---|
| `torrent-add` | the form at `http://192.168.100.101:5678/form/torrent`: a magnet link or the address of a `.torrent` file | qBittorrent downloads it; Telegram: `Torrent added: <name>`, or the reason qBittorrent gave |
| `torrent-done` | qBittorrent, when a torrent finishes | Telegram: `Downloaded: <name>` |
| `music-sync` | every night at 04:00 | every liked track without a file in `/mnt/data/Music/YTMusic` is downloaded, unless it is on the skip list; Telegram: how many tracks could not be downloaded and why, when a track failed that had not failed the night before; with `MUSIC_LOG_LEVEL=debug` also `Music sync finished: <n> added` |
| `music-missing` | the form at `http://192.168.100.101:5678/form/music-missing`: empty, or a part of the artist and title | Telegram: every liked track without a file that is not on the skip list, with its link and the reason the last sync gave |
| `music-skip` | the form at `http://192.168.100.101:5678/form/music-skip`: a part of the artist and title that only one liked track has, or a YouTube link | the track is on the skip list; Telegram: `Will not be downloaded: <name>`, or why not |

1. `.env`: `N8N_PORT`, `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`.
2. `sudo ./setup.sh qbittorrent automations`
3. Follow the printed steps.

A flow changed in the n8n editor is replaced the next time its file in `automations/n8n/flows` changes. To keep an edit, export the flow from n8n into that file.

## Music

1. Google Cloud console: create a project.
2. **APIs & Services → Library → YouTube Data API v3 → Enable**.
3. **Google Auth Platform → Audience**: External, then **Publish app**.
4. **Google Auth Platform → Clients → Create client → TVs and Limited Input devices**.
5. `.env`: `YOUTUBE_CLIENT_ID`, `YOUTUBE_CLIENT_SECRET`.
6. `sudo ./setup.sh automations music`
7. Open the printed link and confirm.
8. Follow the printed steps.

Removing a like removes nothing. A deleted file is downloaded again the next night. To remove a track:

1. `http://192.168.100.101:5678/form/music-skip`
2. Delete the file.

The skip list is `/var/lib/pi-home/music/skipped`, one track per line. What yt-dlp printed during the last 14 syncs is in `/var/lib/pi-home/music/logs`.

A track that `music-missing` lists with `Sign in to confirm your age`, on a Mac with [yt-dlp](https://github.com/yt-dlp/yt-dlp) and the browser logged in to YouTube:

```bash
yt-dlp --cookies-from-browser chrome -f bestaudio -x --embed-metadata --embed-thumbnail \
  -o "/Volumes/data/Music/YTMusic/%(artist,uploader)s - %(title)s.%(ext)s" "<link>"
```

## Photos in Immich

Uploads go to `/mnt/data/Photos/Immich`. Do not rename or delete files there by hand.

1. `sudo ./setup.sh immich`
2. Follow the printed steps.
3. Open `http://192.168.100.101:2283` and create the admin account.
4. Immich: **Administration → Users** → edit the user → **Storage label**: a short name, for example `pavel`.
5. Immich: **Administration → Settings → Storage Template** → on, template `{{y}}/{{y}}-{{MM}}/{{filename}}`.
6. Immich: **Administration → Jobs → Storage Template Migration** → run. Needed only if photos were uploaded before step 5.
7. Phone app: server URL `http://pihome:2283`.

Photos are then stored as `/mnt/data/Photos/Immich/library/pavel/2026/2026-12/IMG_0001.jpg`.

### Adding an external library

1. Copy the folder into `/mnt/data`, for example `Photos/Trip2026`. No spaces in the name.
2. `.env`: `IMMICH_EXTERNAL_DIRS=Photos/Trip2026`. Separate several folders with spaces.
3. `sudo ./setup.sh immich`
4. Follow the printed steps.
5. Immich: **Administration → External Libraries → Create Library**.
6. Add the import path `/mnt/data/Photos/Trip2026`.
7. **Scan**.

### Removing an external library

1. Immich: delete the library.
2. `.env`: take the folder out of `IMMICH_EXTERNAL_DIRS`.
3. CasaOS: **Immich → Settings → immich-server → Volumes** → delete the volume → **Save**.
