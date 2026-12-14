#!/bin/bash
# Host firewall for the Pi. Allows the home network, Tailscale, Docker and the Pi itself;
# blocks everything else coming in. Run with sudo.
# Safe by design: rules are added while the firewall is still OFF, then checked, and only switched on
# if every rule is present. A failure before the last step leaves the Pi exactly as it was (no firewall).
set -euo pipefail
LAN_SUBNET="192.168.1.0/24"   # your home network; change to match your router
[ "$(id -u)" = 0 ] || { echo "Run with: sudo $0"; exit 1; }

echo "1/4 Install ufw"
apt-get install -y -q ufw

if ufw status | grep -q '^Status: active'; then
  echo "ufw is already ON. Not touching it. Current rules:"; ufw status verbose; exit 0
fi

echo "2/4 Add rules (firewall still OFF, nothing blocked yet)"
ufw default deny incoming
ufw default allow outgoing
ufw allow in on lo
ufw allow in on tailscale0 comment 'Tailscale devices (PC, phone)'
ufw allow from "$LAN_SUBNET" comment 'home network: Pi-hole, Home Assistant, Jellyfin, TV, SSH'
ufw allow from 172.17.0.0/16 comment 'Docker default bridge'
ufw allow from 172.18.0.0/16 comment 'Docker stack network (Kuma, Homepage checks)'
ufw allow 41641/udp comment 'Tailscale direct connections'

echo "3/4 Check every rule is in place before switching on"
added=$(ufw show added)
for need in "allow in on lo" "allow in on tailscale0" "allow from $LAN_SUBNET" \
            "allow from 172.17.0.0/16" "allow from 172.18.0.0/16" "allow 41641/udp"; do
  if ! grep -qF "$need" <<<"$added"; then
    echo "MISSING rule: '$need'. Firewall NOT switched on. Nothing changed for your network."; exit 1
  fi
done
echo "  all 6 allow rules present"

echo "4/4 Switch on"
ufw --force enable
systemctl enable ufw >/dev/null 2>&1 || true
ufw status verbose
echo "DONE"
