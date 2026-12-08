#!/bin/sh
# Nightly backup to the USB drive. Runs as root from root's crontab:
#   0 3 * * * /home/<user>/stack/backup.sh >> /var/log/vw-backup.log 2>&1
# Root because Docker creates vw-data/ owned by root.
set -e
umask 077   # backup files readable by root only
mountpoint -q /mnt/backup || { echo "USB backup drive not mounted"; exit 1; }
SRC=/home/<user>/stack/vw-data
DEST=/mnt/backup
sqlite3 "$SRC/db.sqlite3" ".backup '$DEST/vw-db-$(date +%F).sqlite3'"
rsync -a --exclude 'db.sqlite3*' "$SRC/" "$DEST/vw-data/"
find "$DEST" -maxdepth 1 -name 'vw-db-*.sqlite3' -mtime +30 -delete

# All other apps: stop for a few seconds so their databases copy cleanly.
APPS="uptime-kuma homebox wallos actual lubelogger papra grocy forgejo homepage"
cd /home/<user>/stack
trap "docker compose start $APPS" EXIT  # restart apps even if the copy fails
docker compose stop $APPS
rsync -a --delete --exclude vw-data --exclude "*.bak-*" /home/<user>/stack/ "$DEST/stack/"
# Hermes backup zips (made at 02:45 by the user crontab) and helper scripts.
rsync -a /home/<user>/hermes-backups/ "$DEST/hermes/"
rsync -a /home/<user>/bin/ "$DEST/bin/"
echo "Backup OK $(date)"
