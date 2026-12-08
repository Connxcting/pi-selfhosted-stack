#!/bin/sh
# Tells Uptime Kuma OpenCloud answers (it uses host networking, so Kuma cannot check it directly).
curl -fsS -m 10 -o /dev/null http://127.0.0.1:9200/ || exit 0
curl -fsS -m 10 -o /dev/null "http://127.0.0.1:3001/api/push/$(cat "$HOME/.kuma-opencloud-push")?status=up&msg=OK"
