# pi-home

Scripts that set up a Raspberry Pi 5 as the home server: the system runs from an SSD, Tailscale gives remote access, and CasaOS manages the apps. They run on a clean Raspberry Pi OS install.

## Configuration

| Item | Value |
|---|---|
| Board, OS | Raspberry Pi 5, Raspberry Pi OS Lite (64-bit) on Debian 13 (trixie) |
| System drive | the SSD in `SSD_DEVICE`, cloned from the drive the Pi was first started from |
| Boot order | `BOOT_ORDER` in the bootloader EEPROM (`0xf416`: NVMe, then SD card, then USB) |
| Power | `usb_max_current_enable=1` in `/boot/firmware/config.txt` |
| Address | reserved for the Pi in the ISP router's DHCP settings (`LAN_ADDR`); the Pi itself stays on DHCP |
| Remote access | Tailscale |
| Apps | CasaOS (installs Docker), web UI on port 80 |
| Data | `/mnt/data` with `media`, `downloads`, `private`, `backups` |

## Modules

Each module is one step and can be run alone, as a word or as a flag: `sudo ./setup.sh tailscale` and `sudo ./setup.sh --tailscale` are the same.

| Module | What it does |
|---|---|
| `system` | `apt update` and `full-upgrade`, timezone, locale |
| `power` | Sets `usb_max_current_enable=1`. Skipped when `SHOULD_ENABLE_USB_MAX_CURRENT=false` |
| `ssd-boot` | Sets the bootloader boot order and clones the running system to the SSD with [rpi-clone](https://github.com/geerlingguy/rpi-clone). Skipped when `SSD_DEVICE` is empty |
| `static-ip` | Changes nothing. Prints the MAC address to reserve `LAN_ADDR` for, and whether the Pi already has that address |
| `tailscale` | Installs Tailscale and joins the tailnet |
| `casaos` | Installs CasaOS |
| `data-dirs` | Creates the folders in `DATA_DIR` |
| `verify` | Read-only health check, changes nothing |

`tailscale`, `casaos` and `data-dirs` refuse to run while a reboot is pending or while the system still runs from a drive other than `SSD_DEVICE`, so nothing is installed on the drive that is about to be removed.

## Deploying to a new Pi

1. Flash Raspberry Pi OS Lite (64-bit, trixie) to a USB flash drive or SD card with Raspberry Pi Imager. In the Imager settings, enable SSH and set the user and the hostname (for example `pihome`). Connect the SSD and start the Pi from the flash drive.
2. On the Pi, get the scripts:

   ```bash
   sudo apt-get update && sudo apt-get install -y git
   git clone https://github.com/paufau/pi-home.git
   cd pi-home
   ```

3. Create `.env`. Check `SSD_DEVICE` against `lsblk`, and set `LAN_ADDR` and `DATA_OWNER`:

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
6. Reserve the address in the ISP router. This prints the MAC address and the address to reserve:

   ```bash
   cd pi-home
   sudo ./setup.sh static-ip
   ```

7. Install the services and create the data folders:

   ```bash
   sudo ./setup.sh tailscale casaos data-dirs
   ```

   With an empty `TAILSCALE_AUTHKEY`, the `tailscale` module prints a login link and waits until you open it.

8. Check the result:

   ```bash
   sudo ./setup.sh verify
   ```

`sudo ./setup.sh` with no arguments runs every module in the same order. On a Pi that still runs from the flash drive it stops after `static-ip`, because the next modules wait for the system to run from the SSD. Power off, remove the flash drive, power on and run the command again.

In `.env`, write one `NAME=value` per line. Values are read literally, and a comment must be on its own line.

Every module is safe to run again. A re-run with unchanged settings changes nothing.

## Accessing the services

The examples use the default `LAN_ADDR` (`192.168.100.101`), the hostname `pihome` and the user `admin`; substitute your own.

| Service | At home | Away from home (Tailscale) |
|---|---|---|
| CasaOS | `http://192.168.100.101` | `http://pihome` |
| SSH | `ssh admin@192.168.100.101` | `ssh admin@pihome` |
| Apps installed in CasaOS | `http://192.168.100.101:<port>` | `http://pihome:<port>` |

**At home.** The address works from any device on the ISP router's network and from the Wi-Fi networks of `pi-router`, which routes to it. `pihome.local` also works, but only for devices connected to the ISP router directly: mDNS does not cross `pi-router`.

**Away from home.** Install Tailscale on the phone or laptop and log in to the same account as the Pi. The Pi is then reachable by its Tailscale name, with nothing opened on the ISP router. If the name does not resolve, MagicDNS is off in the tailnet; use the address printed by `tailscale ip -4` on the Pi instead.

**CasaOS.** The first visit asks you to create the CasaOS account; there is no default password. The web UI listens on port 80. If that port was taken when CasaOS was installed, the installer chose another one: see `port` in `/etc/casaos/gateway.ini`.

**Apps.** Each app installed from CasaOS gets its own port. Open it from its tile on the CasaOS dashboard, or see the port in the app's settings there.

**Files.** The data folders are in `/mnt/data` on the Pi. In CasaOS they are under Files → Root → `mnt` → `data`.
