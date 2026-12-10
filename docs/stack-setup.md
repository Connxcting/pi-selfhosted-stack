# Pi Home Server

Turn the Pi-hole Pi (Pironman case + NVMe) into a small self-hosted stack without breaking Pi-hole.

## Plan
- **Deploy first:** Vaultwarden (password manager; Bitwarden apps work unchanged)
- **Deploy second:** Jellyfin (media server; direct play only, the Pi 5 has no hardware encoder)
- **HTTPS:** Tailscale `serve` (real cert, remote access, no open router ports)
- **Backups:** nightly to a USB drive (a vault on one SSD with no backup = losing every password at once)
- **Skipped on purpose:** Nextcloud (too heavy), Immich (CPU-heavy indexing), CasaOS/Umbrel (clashes with Pi-hole)

Load: Vaultwarden ~50 MB RAM, Jellyfin ~300–500 MB idle. Fits in 4 GB with Pi-hole.
Nothing uses ports 53/80/443, so Pi-hole is untouched.

## docker-compose.yml (`~/stack/docker-compose.yml`)
Current file on the Pi (Vaultwarden only; Jellyfin gets added after backups work):
```yaml
services:
  vaultwarden:
    image: vaultwarden/server:latest
    container_name: vaultwarden
    restart: unless-stopped
    environment:
      DOMAIN: "https://<pi-name>.<tailnet>.ts.net:8443"
      SIGNUPS_ALLOWED: "false"
    volumes:
      - ./vw-data:/data
    ports:
      - "127.0.0.1:8081:80"     # only reachable through Tailscale, not the LAN
```
Jellyfin block to add later (under `services:`, same indent as `vaultwarden:`):
```yaml
  jellyfin:
    image: jellyfin/jellyfin:latest
    container_name: jellyfin
    restart: unless-stopped
    user: "1000:1000"
    volumes:
      - ./jellyfin/config:/config
      - ./jellyfin/cache:/cache
      - /mnt/media:/media:ro    # your media folder, read-only
    ports:
      - "8096:8096"
```

## Steps

### 0. Health check (run this first, and any time something feels off)
```bash
uptime                        # how long it's been on + load (load under 4 = fine on a Pi 5)
free -h                       # RAM: look at "available"
df -h /                       # disk: Use% under 80% is fine
vcgencmd measure_temp         # under 70'C is fine
vcgencmd get_throttled        # throttled=0x0 = power and heat OK
pihole status                 # should say blocking is enabled
sudo apt update && apt list --upgradable 2>/dev/null | wc -l   # how many updates are waiting
```


### 0b. Move the system from SD card to NVMe (done once)
SD cards wear out; the NVMe is faster and lasts longer. ⚠️ Erases the NVMe.
1. Desktop menu → **Accessories → SD Card Copier**. From: `/dev/mmcblk0` (SD). To: `/dev/nvme0n1` (NVMe). Tick **New Partition UUIDs**. Start.
2. `sudo raspi-config` → **Advanced Options → Boot Order → NVMe/USB Boot** → Finish.
3. `sudo shutdown now`, wait for the green light to stop, unplug, remove the SD card, plug back in. (Internet drops for a minute: Pi-hole is off.)
4. Check: `df -h /` shows `nvme0n1p2` (~458G), `sudo pihole status`, `ping -c 3 google.com`.
5. Keep the SD card in a drawer as a fallback.

### 1. Check what's already there
```bash
uname -m                      # must say aarch64 (64-bit OS)
docker --version              # if "not found", do step 2
sudo ss -tlnp | grep -E ':(53|80|443|8081|8096|8443)\b'
```
Pi-hole should show on 53 and 80 (maybe 443). If 8081, 8096 or 8443 are taken, stop and pick other ports.

### 2. Install Docker (skip if it exists)
```bash
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker $USER
```
Log out and back in. `docker ps` should work without `sudo`.

### 3. Create the stack
```bash
mkdir -p ~/stack && cd ~/stack
id -u                         # usually 1000
nano docker-compose.yml       # paste the file above
```
Change `/mnt/media` to your media folder. If `id -u` is not 1000, change `user:`.

### 4. Tailscale
```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up             # open the link and log in
tailscale status              # shows the Pi's name
```
Admin console → **DNS** → turn on **MagicDNS** and **HTTPS Certificates**.
Put `https://<pi-name>.<tailnet>.ts.net:8443` into `DOMAIN`.

### 5. Start everything
```bash
cd ~/stack
docker compose up -d
docker compose ps             # both "running"
sudo tailscale serve --bg --https=8443 http://127.0.0.1:8081
```

### 6. Vaultwarden account
1. On a device with Tailscale, open `https://<pi-name>.<tailnet>.ts.net:8443` and create your account.
2. Set `SIGNUPS_ALLOWED: "false"`, then `docker compose up -d`.
3. Bitwarden apps → login screen → **Self-hosted** → same URL.

### 7. Backups
⚠️ Formatting erases the drive. Check the device name with `lsblk` first.
```bash
lsblk -f                      # find the drive (e.g. sda1) and its UUID
sudo mkdir -p /mnt/backup
echo 'UUID=<the-uuid> /mnt/backup ext4 defaults,nofail 0 2' | sudo tee -a /etc/fstab
sudo mount -a && mountpoint /mnt/backup
sudo chown $USER:$USER /mnt/backup
sudo apt install -y sqlite3
```
Not ext4? Format it (`sudo mkfs.ext4 /dev/sdX1`, erases it) or change `ext4` in the fstab line. `nofail` = Pi still boots without the drive.

`~/stack/backup.sh` (runs as root: Docker made `vw-data` owned by root, so use full paths, not `~`):
```bash
#!/bin/sh
set -e
umask 077   # new backup files: root-only (rw-------)
mountpoint -q /mnt/backup || { echo "USB backup drive not mounted"; exit 1; }
SRC=/home/<user>/stack/vw-data
DEST=/mnt/backup
sqlite3 "$SRC/db.sqlite3" ".backup '$DEST/vw-db-$(date +%F).sqlite3'"
rsync -a --exclude 'db.sqlite3*' "$SRC/" "$DEST/vw-data/"
find "$DEST" -maxdepth 1 -name 'vw-db-*.sqlite3' -mtime +30 -delete
echo "Backup OK $(date)"
```
```bash
chmod +x ~/stack/backup.sh
sudo ~/stack/backup.sh && ls -l /mnt/backup
(sudo crontab -l 2>/dev/null; echo "0 3 * * * /home/<user>/stack/backup.sh >> /var/log/vw-backup.log 2>&1") | sudo crontab -
sudo crontab -l
sudo sqlite3 /mnt/backup/vw-db-$(date +%F).sqlite3 "PRAGMA integrity_check;"   # prints: ok
```

### 8. Jellyfin
1. Add the `jellyfin` block from `docker-compose.yml`, then `mkdir -p ~/stack/jellyfin/{config,cache,media/movies}` and `docker compose up -d jellyfin`.
2. Put movies in `~/stack/jellyfin/media/movies/<Title (Year)>/`. For a first test, Blender's free movie Sintel (CC BY): `https://download.blender.org/durian/movies/Sintel.2010.1080p.mkv`.
3. Open `http://<pi-ip>:8096`: server name, admin user, then a **Movies** library at `/media/movies`. Leave "Allow remote connections" on (Tailscale traffic counts as remote); leave automatic port mapping off.
4. Tailnet access: `tailscale serve --bg --https=8455 http://<pi-ip>:8096`.
5. Phone: Jellyfin app → `http://<pi-ip>:8096` → play → cast icon → TV.
6. Every Jellyfin app: **Playback → Quality → Maximum** (direct play, no transcoding).
7. Empty library? `ls -l ~/stack/jellyfin/media/movies`: UID 1000 must be able to read the files.

### 9. Monthly maintenance
```bash
cd ~/stack && docker compose pull && docker compose up -d && docker image prune -f
```
Also check `/mnt/backup` has recent files.

## Honest advice
1. **One evening, in order:** prep → Tailscale → Vaultwarden → backup → Jellyfin (~2 hours). Don't start Jellyfin before the backup works.
2. **Vaultwarden is only worth it with the backup.** Self-hosting passwords means I'm the IT department. If I won't test a restore, the free Bitwarden cloud is safer.
3. **Jellyfin only if I actually have movie/show files.** Otherwise skip it.
4. **No new services for a few weeks.** See what I actually use first.

## Efficiency tips
- **Ad-blocking everywhere (Pi-hole over Tailscale):** once Tailscale is set up here, follow Pi-hole Setup, Part 8. Ads get blocked on mobile data too.
- **Put `~/stack` in a private GitHub repo** for history and fast rebuilds. **Never commit the data:**
  ```bash
  cd ~/stack
  printf 'vw-data/\njellyfin/\n' > .gitignore
  git init && git add . && git status   # check vw-data/ and jellyfin/ are NOT listed
  git commit -m "Pi stack"
  ```
- **Log in today's Daily note** as I go: ports, errors, fixes. Link Pi Home Server from it.
- **Resume material:** "Self-hosted Docker stack with Tailscale HTTPS, private networking, and automated SQLite backups." These notes are the proof.
- **Monthly, 5 minutes:** `docker compose pull && docker compose up -d`, then check `/mnt/backup` has fresh files. Set a phone reminder.

Related: Pi-hole Setup, Linux Terminal Cheat Sheet, SQLite, Least Privilege

## Lessons learned
### 2026-12-04: Pi off = "no internet"
Shut the Pi down and the whole house lost internet. The internet was fine; **DNS** was gone. DNS turns `google.com` into an IP address, and the router tells every device to ask Pi-hole. Pi off → nobody can look up names → everything looks dead.
- Test: `ping 1.1.1.1` works (internet up), `ping google.com` fails (DNS down).
- Rule: treat the Pi like the router. Leave it on. Before planned shutdowns, set the router's DNS to automatic/`1.1.1.1`, then set it back.

## Checklist
- [x] System moved from SD card to NVMe
- [x] Health check clean (temp, throttling, disk, Pi-hole)
- [x] 64-bit OS, Docker installed, ports free
- [x] Tailscale + MagicDNS + HTTPS certs
- [x] Vaultwarden running, account created, signups off
- [x] Bitwarden apps on self-hosted URL
- [x] USB backup drive mounted, cron backup running, restore test ok (integrity + data check; full restore drill later)
- [ ] Jellyfin library added, clients on max quality
- [ ] `~/stack` in a private GitHub repo (data folders ignored)
- [ ] Monthly updates + backup check
