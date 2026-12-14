#!/bin/bash
# Three hardening fixes. Run with sudo. The desktop stays on (a monitor will be attached).
#  1) automatic security updates  2) root login over SSH fully off  3) size caps on Docker container logs
# Each step checks itself and stops the script if it fails, so nothing later runs on a bad step.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with: sudo $0"; exit 1; }
STACK="${STACK:-/home/${SUDO_USER:-pi}/stack}"   # folder with docker-compose.yml

echo "1/3 Automatic security updates"
apt-get install -y -q unattended-upgrades
printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' > /etc/apt/apt.conf.d/20auto-upgrades
unattended-upgrade --dry-run >/dev/null 2>&1 || { echo "unattended-upgrade dry run failed; stopping"; exit 1; }
echo "  on: security updates install daily, no automatic reboots"

echo "2/3 Root login over SSH off"
# sshd uses the first value it reads, so this file name sorts first in sshd_config.d.
echo 'PermitRootLogin no' > /etc/ssh/sshd_config.d/00-no-root-login.conf
if ! sshd -t; then rm -f /etc/ssh/sshd_config.d/00-no-root-login.conf; echo "sshd config test failed; removed the change, stopping"; exit 1; fi
systemctl reload ssh   # reload keeps your current SSH session open
sshd -T | grep -qx 'permitrootlogin no' || { echo "root login still allowed; stopping"; exit 1; }
echo "  off"

echo "3/3 Docker log caps (10 MB x 3 files per container)"
if [ -e /etc/docker/daemon.json ]; then
  echo "  /etc/docker/daemon.json already exists, not overwriting it:"; cat /etc/docker/daemon.json; exit 1
fi
printf '{\n  "log-driver": "json-file",\n  "log-opts": { "max-size": "10m", "max-file": "3" }\n}\n' > /etc/docker/daemon.json
python3 -m json.tool /etc/docker/daemon.json >/dev/null
before=$(cd "$STACK" && docker compose ps -q | wc -l)   # only the stack's containers
echo "  restarting Docker and recreating $before containers (apps blink off ~1-2 min; Pi-hole DNS stays up)"
systemctl restart docker
cd "$STACK" && docker compose up -d --force-recreate
sleep 20
after=$(docker compose ps -q | wc -l)
uncapped=$(docker compose ps -q | xargs -r docker inspect --format '{{.Name}} {{index .HostConfig.LogConfig.Config "max-size"}}' | awk '$2!="10m"{print $1}')
echo "  containers running: $after (before: $before)"
[ -z "$uncapped" ] && echo "  all capped" || echo "  NOT capped: $uncapped"
[ "$after" -gt 0 ] && [ "$after" -ge "$before" ] && [ -z "$uncapped" ] || { echo "CHECK FAILED, see above"; exit 1; }
echo "DONE"
