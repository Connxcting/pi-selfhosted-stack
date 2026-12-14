# Raspberry Pi 5 self-hosted stack

A Raspberry Pi 5 (Pironman case, NVMe boot) that started as a Pi-hole ad-blocker and is growing into a small, carefully chosen self-hosted stack, without overloading the hardware or breaking DNS for the house.

> **Status:** Pi-hole, Tailscale, Vaultwarden and 11 more self-hosted apps running behind a Homepage dashboard, with nightly backups of the whole stack (Dec 2026). Jellyfin added Dec 11, which completes the original plan.

## Architecture
```mermaid
flowchart LR
    subgraph LAN["Home network"]
        D[Devices] -->|DNS| PH[Pi-hole]
    end
    subgraph Pi["Raspberry Pi 5 (NVMe)"]
        PH -->|allowed queries| Q[Quad9<br/>Unbound planned]
        VW[Vaultwarden<br/>127.0.0.1:8081]
        APPS[9 Docker apps<br/>all on 127.0.0.1]
        HP[Homepage dashboard]
        HA[Home Assistant + Whisper + Piper<br/>voice for the Echo Show]
        JF[Jellyfin<br/>LAN :8096]
        B[backup.sh<br/>nightly cron]
    end
    TS[Tailscale serve<br/>HTTPS :8443-8455] --> VW
    TS --> APPS
    TS --> HP
    P[Phone / laptop<br/>anywhere] -->|tailnet| TS
    P -->|DNS over tailnet| PH
    B -->|SQLite .backup + rsync| USB[(USB backup drive)]
```

## Services
| Service | Purpose | Exposure | Status |
|---|---|---|---|
| **Pi-hole** | Network-wide DNS ad/tracker blocking | LAN + tailnet | ✅ running (Ethernet only) |
| **Tailscale** | HTTPS + remote access, no open router ports | tailnet | ✅ running (Pi, PC, phone) |
| **Vaultwarden** | Self-hosted Bitwarden-compatible password manager | tailnet only (HTTPS) | ✅ running, signups off |
| **Uptime Kuma** | Watches every service and Hermes | tailnet only (HTTPS :8444) | ✅ running |
| **Homebox** | Home inventory | tailnet only (HTTPS :8445) | ✅ running |
| **Wallos** | Subscription tracker | tailnet only (HTTPS :8446) | ✅ running |
| **Actual Budget** | Budgeting | tailnet only (HTTPS :8447) | ✅ running |
| **Grocy** | Groceries and pantry | tailnet only (HTTPS :8449) | ✅ running |
| **LubeLogger** | Vehicle maintenance log | tailnet only (HTTPS :8450) | ✅ running |
| **Papra** | Document archive | tailnet only (HTTPS :8451) | ✅ running |
| **Forgejo** | Private Git server | tailnet only (HTTPS :8452) | ✅ running |
| **Homepage** | One dashboard with a live up/down tile per app | tailnet only (HTTPS :8453) | ✅ running, pinned to the PC taskbar |
| **Backups** | Nightly `sqlite3 .backup` for the vault + rsync of the whole stack to an ext4 USB drive | local | ✅ 03:00 cron, tested |
| **Donetick** | Chores | tailnet only (HTTPS :8448) | ✅ running, sign-up closed |
| **OpenCloud** | File sync | tailnet only (HTTPS :8454) | ✅ running |
| **Home Assistant** | Smart home hub and voice pipeline for the Echo Show ("Roberto AI") | LAN (:8123) | ✅ running |
| **Whisper** | Speech to text for Home Assistant (Wyoming) | localhost only (:10300) | ✅ running |
| **Piper** | Text to speech for Home Assistant (Wyoming) | localhost only (:10200) | ✅ running |
| **Jellyfin** | Media server (direct play) | LAN (:8096, for casting to the TV) + tailnet (HTTPS :8455) | ✅ running, test movie casts to the TV |
| **Unbound** | Private recursive DNS with DNSSEC | localhost only | planned |

## Design decisions
- **Tailscale instead of port forwarding.** It gives a real TLS certificate and remote access without exposing anything to the internet.
- **Vaultwarden bound to `127.0.0.1`.** It's only reachable through `tailscale serve`, which applies least privilege at the network level.
- **Move off the SD card first.** The Pi was still booting from its SD card even though an NVMe was installed. I cloned it to the NVMe with SD Card Copier and changed the boot order before installing anything, so the vault never lived on a card that wears out.
- **Backups before features.** A nightly `sqlite3 .backup` (consistent even while the database is in use) goes to a separate USB drive. The script refuses to run if the drive isn't mounted, so it never "backs up" onto the same disk. It runs as root with `umask 077`, so the copies are root-only. Real passwords went into the vault only after a backup was checked with `PRAGMA integrity_check`.
- **Direct play only for Jellyfin.** The Pi 5 has no hardware video encoder, so clients are set to max quality to avoid CPU transcoding.
- **Movies stay out of the backup.** `backup.sh` skips `jellyfin/media` and `jellyfin/cache`, so movie files can't fill the USB drive. Jellyfin's settings and watch history are still backed up.
- **Check the router before opening Pi-hole to the tailnet.** Pi-hole's "Permit all origins" is only safe when port 53 isn't forwarded. I tested ports 53, 80 and 443 from outside before turning it on.
- **Every app on `127.0.0.1`, one Tailscale HTTPS port each.** Same pattern as Vaultwarden: nothing listens on the LAN, and no reverse proxy is needed. Caddy was skipped because Tailscale already provides the certificates and Pi-hole owns ports 80/443.
- **Stop apps briefly for backups.** Most apps keep SQLite databases. The backup stops them for a few seconds, copies `~/stack`, and a `trap` starts them again even if the copy fails, so a copy is never taken mid-write.
- **Secrets in `.env`, not the compose file.** Papra and Homebox need random secrets; they live in a `chmod 600` `.env` (see `.env.example`).
- **No Docker socket for the dashboard.** Homepage checks each app over the Docker network by container name instead of mounting `docker.sock`, which would give it root-level control of the host.
- **Skipped on purpose:** Proxmox (it replaces the OS and targets x86 PCs, so it belongs on a separate machine), Frigate (the cameras here are Blink, which have no local RTSP stream), Nextcloud (too heavy), Immich (CPU-heavy ML indexing; maybe later, the Pi has 8 GB), CasaOS/Umbrel (they take over the system and clash with Pi-hole's ports).

## Run it yourself
1. Install Docker and Tailscale on a 64-bit Raspberry Pi OS, and turn on MagicDNS and HTTPS certificates in Tailscale.
2. Clone this repo to `~/stack`, copy `.env.example` to `.env`, fill in the secrets and run `chmod 600 .env`.
3. Replace `<pi-name>.<tailnet>` in `docker-compose.yml` and `homepage/services.yaml` with your Pi's Tailscale name.
4. Run `docker compose config -q` to check the file, then `docker compose up -d`.
5. Publish each app to your tailnet, for example `tailscale serve --bg --https=8444 http://127.0.0.1:3001`. Run `sudo tailscale set --operator=$USER` once first so this works without sudo.
6. Create your account in each app, then change any default login (Grocy starts as `admin` / `admin`). Homebox, Papra and Forgejo ship here with sign-up turned off, so set `HBOX_OPTIONS_ALLOW_REGISTRATION`, `AUTH_IS_REGISTRATION_ENABLED` and `FORGEJO__service__DISABLE_REGISTRATION` to allow sign-up while you register, then back. Turn on LubeLogger's login under Settings → Enable Authentication.

`docs/stack-setup.md` walks through the first service (Vaultwarden) and the backup drive in more detail.

## Repo layout
| File | What it is |
|---|---|
| `docker-compose.yml` | The whole stack (placeholders, no secrets) |
| `.env.example` | Names of the secrets the stack needs |
| `backup.sh` | Nightly backup of the vault and every app (root cron, 03:00, logs to `/var/log/vw-backup.log`) |
| `homepage/` | Dashboard layout and service tiles |
| `scripts/hermes-heartbeat.sh` | Cron job (every minute) that pings an Uptime Kuma push monitor only while the Hermes Agent service is healthy |
| `scripts/opencloud-heartbeat.sh` | Cron job (every minute) that pings an Uptime Kuma push monitor while OpenCloud answers on localhost |
| `scripts/hermes-nightly-backup.sh` | 02:45 cron: `hermes backup` zip (newest 3 kept), which `backup.sh` then copies to USB |
| `docs/pihole-setup.md` | Full Pi-hole guide: install, network, blocklists, Unbound, Tailscale, maintenance |
| `docs/stack-setup.md` | Step-by-step for the Docker stack, Tailscale and backups |
| `scripts/close-ports.sh` | Closes unused ports (111, 8086, 34001) and makes SSH key-only |
| `scripts/firewall.sh` | ufw host firewall: home network, Tailscale and Docker allowed, everything else blocked; switches on only after every rule is confirmed |
| `scripts/harden.sh` | Automatic security updates, root SSH login off, Docker log caps |
| `docs/hardening.md` | What was locked down, why, and how each change was checked |

## Lessons learned
<!-- Add an entry every time something breaks or surprises you. This section is the most interesting part for readers. -->
| Date | Problem | Cause | Fix |
|---|---|---|---|
| 2026-12-04 | Shutting down the Pi took the whole house offline | Every device uses Pi-hole for DNS; the internet itself was fine | Leave the Pi on; before planned shutdowns, set the router's DNS to automatic |
| 2026-12-04 | `df -h /` showed `mmcblk0p2` | The system was running from the SD card, not the NVMe | SD Card Copier → NVMe, boot order NVMe first, SD card kept as a fallback |
| 2026-12-04 | First `findmnt --verify` failed after adding the USB drive to fstab | The mount folder `/mnt/backup` didn't exist yet | `sudo mkdir -p /mnt/backup`, then verify again before mounting |
| 2026-12-04 | `ls -l` showed the backup readable by everyone | Default file permissions | `umask 077` in the script, `chmod 600` on the existing file |
| 2026-12-04 | PC couldn't log in to Vaultwarden | Tailscale wasn't connected on the PC; the Bitwarden region option only shows on the first login screen | Connect Tailscale; go back to the email screen and pick Self-hosted |
| 2026-12-07 | OpenCloud login would fail from a normal Docker container | OpenCloud must reach its own public URL, and Tailscale's firewall drops traffic to the Pi's Tailscale IP that comes from Docker bridge networks | Run OpenCloud with `network_mode: host`, listening only on `127.0.0.1:9200`, with `extra_hosts` pointing its URL at the Tailscale IP |
| 2026-12-07 | Homebox crash-looped on first start | New versions refuse to start without `HBOX_AUTH_API_KEY_PEPPER` (32+ bytes) | Generated one with `openssl rand -base64 48` into `.env` |
| 2026-12-07 | Dashboard health checks would never reach the apps | Apps listen on the host's `127.0.0.1`, which `host.docker.internal` can't reach from a container | Check apps by container name on the shared Docker network (`http://actual:5006`) |
| 2026-12-07 | `tailscale serve` said "Access denied" | Changing serve config needs root by default | One-time `sudo tailscale set --operator=$USER` |
| 2026-12-07 | The Hermes Agent gateway had restarted 425 times | A second, unmanaged copy started after a crash and held the lock | Stopped the stray copy so systemd owns it; Uptime Kuma alerts planned |
| 2026-12-04 | The Pi had two LAN addresses | Ethernet and Wi-Fi were both connected | Checked the router hands out the Ethernet address as DNS, then `nmcli radio wifi off` |
| 2026-12-08 | The Echo heard its wake word but never answered | Home Assistant's voice assistant had no speech-to-text or text-to-speech engine | Added Whisper and Piper containers and connected them with the Wyoming Protocol integration at `127.0.0.1` |
| 2026-12-08 | HACS refused to install | Home Assistant 2026.11 and newer replaced HACS with the built-in Marketplace | Installed community integrations from Settings > Marketplace |
| 2026-12-08 | Couldn't edit Home Assistant's `.storage` files from the host | The files are owned by root inside the container | Stop Home Assistant, edit them through a throwaway `docker run` of the same image, back them up first, then start it again |
| 2026-12-14 | Docker log caps in `daemon.json` didn't apply to running containers | Log settings are fixed when a container is created | Restart Docker, then `docker compose up -d --force-recreate`, and check each container's `LogConfig` |

## Security notes
- Service data (`vw-data/`, every app's data folder), `.env` files and Pi-hole Teleporter exports are git-ignored.
- No real IPs, hostnames or tailnet names in this repo; placeholders like `<pi-ip>` are used instead.
- Host firewall (ufw), SSH key-only with root login off, automatic security updates, unused ports closed. Details in [`docs/hardening.md`](docs/hardening.md).
- Apps are reachable only from the home network and Tailscale. Nothing is exposed to the public internet.
