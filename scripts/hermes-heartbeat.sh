#!/bin/sh
# Tells Uptime Kuma Hermes is healthy: service active and no stray --idle-exit copy.
export XDG_RUNTIME_DIR=/run/user/$(id -u)
systemctl --user is-active -q hermes-gateway || exit 0
pgrep -f "gateway run --quiet --idle-exit" >/dev/null && exit 0
curl -fsS -m 10 "http://127.0.0.1:3001/api/push/$(cat "$HOME/.kuma-hermes-push")?status=up&msg=OK" >/dev/null
