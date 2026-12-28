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
| Photos | Immich from its official compose file in `/opt/immich`, web UI on port 2283, uploads in `/mnt/data/Photos/Immich` |
| Network share | Samba share `data` for `/mnt/data`, announced over mDNS by avahi |

## Modules

Each module is one step and can be run alone, as a word or as a flag: `sudo ./setup.sh tailscale` and `sudo ./setup.sh --tailscale` are the same.

| Module | What it does |
|---|---|
| `system` | `apt update` and `full-upgrade`, timezone, locale |
| `power` | Sets `usb_max_current_enable=1`. Skipped when `SHOULD_ENABLE_USB_MAX_CURRENT=false` |
| `ssd-boot` | Sets the bootloader boot order and clones the running system to the SSD with [rpi-clone](https://github.com/geerlingguy/rpi-clone). Skipped when `SSD_DEVICE` is empty |
| `tailscale` | Installs Tailscale and joins the tailnet |
| `casaos` | Installs CasaOS |
| `data-dirs` | Creates the folders in `DATA_DIR` |
| `immich` | Installs Immich with uploads in `IMMICH_UPLOAD_DIR` and mounts `IMMICH_EXTERNAL_DIRS` into it. Skipped when `IMMICH_UPLOAD_DIR` is empty |
| `samba` | Shares `DATA_DIR` over SMB as `SAMBA_SHARE`. Open to everyone when `SAMBA_PASSWORD` is empty, otherwise `DATA_OWNER` logs in with that password. Skipped when `SAMBA_SHARE` is empty |
| `static-ip` | Gives `LAN_IFACE` the static address `LAN_ADDR`, or returns it to DHCP when `LAN_MODE=dhcp` |
| `verify` | Read-only health check, changes nothing |

`tailscale`, `casaos`, `data-dirs`, `immich` and `samba` refuse to run while a reboot is pending or while the system still runs from a drive other than `SSD_DEVICE`, so nothing is installed on the drive that is about to be removed.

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
   sudo ./setup.sh tailscale casaos data-dirs immich samba static-ip
   ```

   With an empty `TAILSCALE_AUTHKEY`, the `tailscale` module prints a login link and waits until you open it.

   The `static-ip` module runs last because it changes the address of `eth0`. If you are connected over SSH on the old address, the session drops at that point and the change still completes.

7. Reconnect on the static address and check the result:

   ```bash
   cd pi-home
   sudo ./setup.sh verify
   ```

`sudo ./setup.sh` with no arguments runs every module in the same order. On a Pi that still runs from the flash drive it stops after `ssd-boot`, because the next modules wait for the system to run from the SSD. Power off, remove the flash drive, power on and run the command again.

In `.env`, write one `NAME=value` per line. Every setting from `.env.example` must be present, except the `IMMICH_*` and `SAMBA_*` ones: without them Immich is not installed and nothing is shared. Values are read literally, and a comment must be on its own line.

Every module is safe to run again. A re-run with unchanged settings changes nothing and leaves `eth0` alone.

## Accessing the services

The examples use the default `LAN_ADDR` (`192.168.100.101`), the hostname `pihome` and the user `admin`; substitute your own.

| Service | At home | Away from home (Tailscale) |
|---|---|---|
| CasaOS | `http://192.168.100.101` | `http://pihome` |
| SSH | `ssh admin@192.168.100.101` | `ssh admin@pihome` |
| Immich | `http://192.168.100.101:2283` | `http://pihome:2283` |
| Apps installed in CasaOS | `http://192.168.100.101:<port>` | `http://pihome:<port>` |
| Network share | `smb://192.168.100.101/data` | `smb://pihome/data` |

**At home.** The address works from any device on the ISP router's network and from the Wi-Fi networks of `pi-router`, which routes to it. `pihome.local` also works: on the Wi-Fi networks of `pi-router` it resolves because the router repeats mDNS (its `mdns` module).

**Away from home.** Install Tailscale on the phone or laptop and log in to the same account as the Pi. The Pi is then reachable by its Tailscale name, with nothing opened on the ISP router. If the name does not resolve, MagicDNS is off in the tailnet; use the address printed by `tailscale ip -4` on the Pi instead.

**CasaOS.** The first visit asks you to create the CasaOS account; there is no default password. The web UI listens on port 80. If that port was taken when CasaOS was installed, the installer chose another one: see `port` in `/etc/casaos/gateway.ini`.

**Apps.** Each app installed from CasaOS gets its own port. Open it from its tile on the CasaOS dashboard, or see the port in the app's settings there.

**Files.** The data folders are in `/mnt/data` on the Pi. In CasaOS they are under Files → Root → `mnt` → `data`.

**Network share.** `/mnt/data` is shared over SMB as `data`. On a Mac, `pihome` appears in Finder under Network; on an iPhone, in Files → Browse → Shared; nothing has to be typed. On the Wi-Fi networks of `pi-router` this needs its `mdns` module. On Windows, open `\\192.168.100.101\data` in Explorer. With an empty `SAMBA_PASSWORD`, connect as a guest; otherwise log in as `DATA_OWNER` with that password.

## Photos in Immich

The first visit to `http://192.168.100.101:2283` creates the admin account; the phone app takes the same address as its server URL. Do not also install Immich from the CasaOS store: both would use port 2283.

Uploads are in `/mnt/data/Photos/Immich`, so the network share shows them. For readable folder names, turn on **Administration → Settings → Storage Template**. Do not rename or delete files there by hand; do it in Immich.

To upgrade Immich, delete `/opt/immich/docker-compose.yml` and `/opt/immich/example.env` and run the module again.

### Adding a folder as an external library

An external library is a folder Immich shows without moving or changing its files. Use it for photos you copy to the Pi yourself.

1. Put the folder in `/mnt/data`, for example `Photos/Trip2026`, through the network share. The name must not contain spaces.
2. Add it to `IMMICH_EXTERNAL_DIRS` in `.env`: `IMMICH_EXTERNAL_DIRS=Photos/Trip2026 Photos/Scans`.
3. Apply it. This restarts Immich with the folder mounted read-only; a folder that does not exist yet is created:

   ```bash
   sudo ./setup.sh immich
   ```

4. In Immich, open **Administration → External Libraries → Create Library** and pick the user who should own the photos.
5. In the new library, add an import path. It is the same path as on the Pi: `/mnt/data/Photos/Trip2026`.
6. Choose **Scan**. The photos appear in that user's timeline.

Files added later appear after the next scheduled scan (**Administration → Settings → External Library**) or when you choose **Scan**.

To remove a folder from Immich, delete the library in Immich, take the folder out of `IMMICH_EXTERNAL_DIRS` and run the module again. The files stay on the Pi.
