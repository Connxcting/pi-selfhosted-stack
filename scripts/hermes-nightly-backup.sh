#!/bin/sh
# Hermes settings, memory, skills and jobs to ~/hermes-backups (keeps newest 3); backup.sh copies them to USB at 03:00.
export PATH=$HOME/.local/bin:$PATH
hermes backup -o "$HOME/hermes-backups/hermes-backup-$(date +%F).zip" -k 3 >/dev/null
crontab -l > "$HOME/hermes-backups/crontab.txt"
