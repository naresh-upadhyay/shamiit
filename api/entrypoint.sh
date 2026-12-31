#!/bin/sh
set -e

mkdir -p /app/volumes/uploads /app/volumes/antigravity_home /app/assets/backups /app/assets/campus_images /app/assets/nginx_domains
if [ "$(id -u)" = "0" ]; then
  chown -R 1001:1001 /app/volumes/uploads /app/volumes/antigravity_home /app/assets 2>/dev/null || true
  exec setpriv --reuid=1001 --regid=1001 --clear-groups "$@"
fi

exec "$@"
