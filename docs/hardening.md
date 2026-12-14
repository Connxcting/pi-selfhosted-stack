# Hardening the Pi

What was locked down on 2026-12-14, why, and how each change was checked. The three scripts are in `scripts/` and all run with sudo.

## Order

1. `close-ports.sh`: security update, close unused ports, SSH key-only
2. `firewall.sh`: host firewall (ufw)
3. `harden.sh`: automatic security updates, no root login, Docker log caps

## 1. Close unused ports (`close-ports.sh`)

A check of the Pi's listening ports found three that nothing needed:

| Port | What it was | Action |
|---|---|---|
| 111 | rpcbind (only used for NFS, which this Pi doesn't serve) | disabled and masked |
| 8086 | InfluxDB, storing history for the Pironman 5 case dashboard | removed |
| 34001 | Pironman 5 case dashboard | removed (the case fans keep working without it) |

The same script turns off SSH password login, so only SSH keys work.

**Checked:** `ss -tln` shows none of the three ports. A password login attempt was refused.

## 2. Host firewall (`firewall.sh`)

ufw denies all incoming traffic except:

- the Pi itself (`lo`)
- Tailscale devices (`tailscale0`) and Tailscale direct connections (41641/udp)
- the home network (`LAN_SUBNET` at the top of the script)
- the two Docker networks, so containers can reach the host (Uptime Kuma and Homepage health checks)

The script can't lock you out halfway. It adds every rule while the firewall is still off, checks that all six allow rules are present, and only then switches it on. If a rule is missing, it stops and changes nothing.

Docker-published ports can bypass ufw. In this stack, the only ports published outside the Pi are bound to the home-network address, which the firewall allows anyway. New apps should publish on `127.0.0.1` or the LAN address, never `0.0.0.0`.

**Checked:** after the firewall went on, SSH over Tailscale, Pi-hole (web admin and DNS), Jellyfin (LAN and Tailscale) and Home Assistant all answered.

## 3. Updates, root login, Docker logs (`harden.sh`)

- **Automatic security updates:** `unattended-upgrades` installs security updates daily. It never reboots the Pi on its own.
- **Root login over SSH off:** `PermitRootLogin no` in `sshd_config.d/00-no-root-login.conf`. The root password was already locked. The script runs `sshd -t` first and removes the change if the config test fails.
- **Docker log caps:** each container's log is capped at 10 MB × 3 files, so logs can't fill the SD card. The caps only apply to new containers, so the script restarts Docker and recreates the stack, then checks that every container came back with the cap.

**Checked:** all 17 containers running with `max-size 10m`. DNS and every app answered afterward.

## Kept on purpose

- **Desktop (lightdm):** left running because a monitor will be attached to the Pi.

## How changes get reviewed

Every script is reviewed by a second AI (OpenAI Codex) before it runs. Its findings are checked by hand. Real bugs get fixed (for example, the log check was narrowed to the stack's own containers), and false alarms are written down so they aren't raised again.
