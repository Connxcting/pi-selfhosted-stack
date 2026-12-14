#!/bin/bash
# Security update, close unused ports 111/8086/34001, and make SSH key-only. Run with sudo.
# Ports: 111 = rpcbind (not needed, no NFS), 8086 + 34001 = Pironman 5 case dashboard and its InfluxDB
# (the case fans keep working without them).
set -e
[ "$(id -u)" = 0 ] || { echo "Run with: sudo $0"; exit 1; }
echo "1/4 Security update"; apt-get update -q && apt-get full-upgrade -y -q
echo "2/4 Turn off rpcbind (port 111)"
systemctl disable --now rpcbind.service rpcbind.socket && systemctl mask rpcbind.service rpcbind.socket
echo "3/4 Remove Pironman dashboard + InfluxDB (ports 34001, 8086); fans keep working"
cp -a /etc/influxdb "/etc/influxdb.bak-$(date +%F)" 2>/dev/null || true
echo y | /usr/local/bin/pironman5 --remove-dashboard
/usr/local/bin/pironman5 --enable-history false || true
systemctl restart pironman5.service; sleep 5
systemctl is-active pironman5.service
echo "4/4 SSH key-only"
echo 'PasswordAuthentication no' > /etc/ssh/sshd_config.d/10-keys-only.conf
sshd -t && systemctl reload ssh
still=$(ss -tlnH | awk '{print $4}' | grep -E ':(111|8086|34001)$' || true)
[ -z "$still" ] || { echo "STILL OPEN: $still"; exit 1; }
echo; echo "DONE. Ports 111, 8086 and 34001 are closed."
