#!/usr/bin/env bash
set -euo pipefail

if [ -z "${VPS_HOST:-}" ]; then
  echo "VPS_HOST secret missing!"
  exit 1
fi

ls -lh master-web-dist.tar.gz
test -s master-web-dist.tar.gz

VPS_IPV4=$(getent ahostsv4 "$VPS_HOST" 2>/dev/null | awk '{print $1; exit}' || true)
TARGET_HOST="${VPS_IPV4:-$VPS_HOST}"
mkdir -p ~/.ssh

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "ssh_unreachable=false"
    echo "deployed=false"
  } >> "$GITHUB_OUTPUT"
fi

# Cooldown briefly after backend job completes, then test TCP :22 reachability.
sleep 10
TCP_OK=0
for probe in 1 2 3; do
  if timeout 12 bash -c "</dev/tcp/$TARGET_HOST/22" 2>/dev/null; then
    TCP_OK=1
    break
  fi
  echo "TCP port 22 pre-flight timed out ($probe/3) from this runner..."
  sleep 5
done

if [ "$TCP_OK" != "1" ]; then
  if [ "${IS_FALLBACK:-0}" = "1" ]; then
    echo "::error::Port 22 unreachable from fallback runner VM."
    exit 1
  fi
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    {
      echo "ssh_unreachable=true"
      echo "deployed=false"
    } >> "$GITHUB_OUTPUT"
  fi
  echo "::warning::Port 22 unreachable from primary runner VM; handing off cleanly to fallback runner."
  exit 0
fi

if [ -n "${VPS_SSH_KNOWN_HOSTS:-}" ]; then
  printf "%s\n" "$VPS_SSH_KNOWN_HOSTS" >> ~/.ssh/known_hosts
elif [ "$TARGET_HOST" = "187.127.158.6" ]; then
  echo "187.127.158.6 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA9JXaqglmqtpCrsKSePZ53+kqP9shNoramlFVsUd8JL" >> ~/.ssh/known_hosts
else
  echo "::error::Unpinned VPS host $TARGET_HOST — configure VPS_SSH_KNOWN_HOSTS secret."
  exit 1
fi
test -s ~/.ssh/known_hosts || { echo "Missing pinned SSH host key"; exit 1; }

CM_SOCK="/tmp/cm-3a-$$"
SSH_OPTS="-4 -o BatchMode=yes -o ConnectTimeout=25 -o StrictHostKeyChecking=yes -o ServerAliveInterval=15 -o ServerAliveCountMax=6 -o ControlMaster=auto -o ControlPersist=300 -o ControlPath=${CM_SOCK}"
cleanup() {
  ssh -O exit -o "ControlPath=${CM_SOCK}" "root@$TARGET_HOST" >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo ">>> Streaming master-web-dist into web_next & syncing into mounted volumes/web..."
SWAP_OK=0
for attempt in 1 2 3 4; do
  if cat master-web-dist.tar.gz | ssh $SSH_OPTS "root@$TARGET_HOST" '
    set -e
    cd /root/shamiit-master/volumes
    rm -rf web_next
    mkdir -p web_next
    tar -xzf - -C web_next
    test -s web_next/index.html
    test -s web_next/main.dart.js
    test -s web_next/flutter_bootstrap.js
    # Pre-swap integrity check: confirm every deferred chunk referenced by main.dart.js exists on disk
    MISSING=0
    TOTAL_PARTS=0
    for p in $(grep -oE "main\.dart\.js_[0-9]+\.part\.js" web_next/main.dart.js | sort -u); do
      TOTAL_PARTS=$((TOTAL_PARTS + 1))
      if [ ! -s "web_next/$p" ]; then
        echo "MISSING_CHUNK: $p" >&2
        MISSING=$((MISSING + 1))
      fi
    done
    test "$MISSING" -eq 0
    echo "VERIFIED_DEFERRED_CHUNKS=$TOTAL_PARTS"
    touch .ui_swap_active
    # Retain previous deferred JS chunks temporarily so active open browser tabs never hit 404 mid-deploy
    if [ -d web ]; then
      find web -maxdepth 1 -name "main.dart.js_*.part.js" -exec cp -n {} web_next/ \; 2>/dev/null || true
    fi
    rm -rf web_previous
    if [ -d web ]; then mv web web_previous; fi
    mv web_next web
    cd /root/shamiit-master
    # Force-recreate master-nginx so Docker rebinds /usr/share/nginx/html to the new web/ directory inode
    docker compose up -d --force-recreate --no-deps master-nginx
    docker exec shamiit-master-nginx nginx -t
  ' >ui_swap.log 2>&1; then
    cat ui_swap.log
    SWAP_OK=1
    break
  fi
  cat ui_swap.log
  echo "Retrying UI atomic swap SSH session ($attempt/4)..."
  sleep $((attempt * 5))
done
if [ "$SWAP_OK" != "1" ]; then
  ERR_MSG=$(tail -n 25 ui_swap.log | tr '\r' ' ' | sed ':a;N;$!ba;s/\n/%0A/g' | cut -c1-1500)
  echo "::error::UI atomic swap failed: $ERR_MSG"
  exit 1
fi

echo ">>> Verifying UI HTML, JS bundle, API proxy & Supabase Edge routes..."
VERIFY_OK=0
for v_attempt in 1 2 3; do
  if ssh $SSH_OPTS "root@$TARGET_HOST" '
    set -e
    cd /root/shamiit-master
    ANON=$(grep "^ANON_KEY=" .env | head -n1 | cut -d= -f2- | tr -d "\r\n")
    READY=0
    for i in $(seq 1 15); do
      if curl -fsS --max-time 5 http://127.0.0.1:9080/ | grep -q "shamiit-boot-loader" \
        && curl -fsSI --max-time 5 http://127.0.0.1:9080/assets/assets/images/feature_showcase_3d.jpg | grep -q "200" \
        && curl -fsSI --max-time 5 http://127.0.0.1:9080/main.dart.js | grep -q "200" \
        && curl -fsSI --max-time 5 http://127.0.0.1:9080/flutter_bootstrap.js | grep -q "200" \
        && curl -fsS --max-time 5 http://127.0.0.1:9080/health | grep -q "healthy" \
        && curl -fsS --max-time 5 http://127.0.0.1:9080/api/public/overview | grep -qE "edushamiit_starter|edushamiit_premium|growth_partner" \
        && [ "$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 -H "apikey: $ANON" http://127.0.0.1:9080/auth/v1/health)" = "200" ] \
        && curl -fsS --max-time 5 http://127.0.0.1:9080/storage/v1/status >/dev/null; then
        READY=1
        break
      fi
      sleep 2
    done
    if [ "$READY" != "1" ]; then
      echo "UI/Nginx verification failed; printing endpoint status & nginx logs:"
      curl -s -o /dev/null -w "/ -> %{http_code}\n" http://127.0.0.1:9080/ || true
      curl -s -o /dev/null -w "/main.dart.js -> %{http_code}\n" http://127.0.0.1:9080/main.dart.js || true
      curl -s -o /dev/null -w "/flutter_bootstrap.js -> %{http_code}\n" http://127.0.0.1:9080/flutter_bootstrap.js || true
      curl -s -o /dev/null -w "/health -> %{http_code}\n" http://127.0.0.1:9080/health || true
      curl -s -o /dev/null -w "/api/public/overview -> %{http_code}\n" http://127.0.0.1:9080/api/public/overview || true
      curl -s -o /dev/null -w "/auth/v1/health -> %{http_code}\n" -H "apikey: $ANON" http://127.0.0.1:9080/auth/v1/health || true
      curl -s -o /dev/null -w "/storage/v1/status -> %{http_code}\n" http://127.0.0.1:9080/storage/v1/status || true
      docker logs --tail 50 shamiit-master-nginx || true
      exit 1
    fi
    rm -f /root/shamiit-master/volumes/.ui_swap_active
    echo "UI_AND_GATEWAY_E2E_VERIFIED"
  '; then
    VERIFY_OK=1
    break
  fi
  echo "Retrying gateway verification SSH session ($v_attempt/3)..."
  sleep 5
done
test "$VERIFY_OK" = "1"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "deployed=true" >> "$GITHUB_OUTPUT"
fi
