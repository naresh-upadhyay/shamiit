#!/bin/sh
if [ -f /health.py ]; then
  python3 /health.py &
fi

API_KEY="${LIVEKIT_API_KEY:-devkey}"
API_SECRET="${LIVEKIT_API_SECRET:-}"
if [ -z "$API_SECRET" ]; then
  echo "ERROR: LIVEKIT_API_SECRET must be set" >&2
  exit 1
fi
REDIS_HOST="${REDIS_HOST:-master-redis}"
REDIS_PORT="${REDIS_PORT:-6379}"
REDIS_PASSWORD="${REDIS_PASSWORD:-}"
IS_TLS="false"

if [ ! -z "$REDIS_URL" ]; then
  case "$REDIS_URL" in rediss://*) IS_TLS="true" ;; esac
  REDIS_CLEAN="${REDIS_URL#*://}"
  case "$REDIS_CLEAN" in
    *@*)
      REDIS_AUTH="${REDIS_CLEAN%%@*}"
      REDIS_HOST_PORT="${REDIS_CLEAN#*@}"
      REDIS_PASSWORD="${REDIS_AUTH#*:}"
      ;;
    *)
      REDIS_HOST_PORT="$REDIS_CLEAN"
      ;;
  esac
  REDIS_HOST="${REDIS_HOST_PORT%%:*}"
  case "$REDIS_HOST_PORT" in *:*) REDIS_PORT="${REDIS_HOST_PORT#*:}" ;; esac
fi

cat <<EOF > /tmp/egress.yaml
api_key: "${API_KEY}"
api_secret: "${API_SECRET}"
ws_url: "${LIVEKIT_WS_URL:-ws://master-livekit:7880}"
health_port: ${EGRESS_HEALTH_PORT:-7980}
insecure: ${LIVEKIT_INSECURE:-true}
log_level: "${EGRESS_LOG_LEVEL:-info}"
enable_chrome_sandbox: false
template_base: "${TEMPLATE_BASE:-http://localhost:7980}"

cpu_cost:
  room_composite_cpu_cost: ${EGRESS_CPU_COST:-1.5}

chrome_extra_args:
  - "--no-sandbox"
  - "--disable-setuid-sandbox"
  - "--disable-extensions"
  - "--disable-gpu"
  - "--use-gl=swiftshader"
  - "--disable-dev-shm-usage"
  - "--autoplay-policy=no-user-gesture-required"
  - "--disable-background-timer-throttling"
  - "--disable-renderer-backgrounding"
  - "--disable-backgrounding-occluded-windows"
  - "--disable-ipc-flooding-protection"
EOF

if [ ! -z "$REDIS_PASSWORD" ]; then
cat <<EOF >> /tmp/egress.yaml
redis:
  address: "${REDIS_HOST}:${REDIS_PORT}"
  password: "${REDIS_PASSWORD}"
EOF
else
cat <<EOF >> /tmp/egress.yaml
redis:
  address: "${REDIS_HOST}:${REDIS_PORT}"
EOF
fi

if [ ! -z "$S3_BUCKET" ] || [ ! -z "$MINIO_BUCKET" ]; then
cat <<EOF >> /tmp/egress.yaml
s3:
  access_key: "${S3_ACCESS_KEY:-${MINIO_ACCESS_KEY:-${MINIO_ROOT_USER:-}}}"
  secret: "${S3_SECRET:-${S3_SECRET_KEY:-${MINIO_SECRET_KEY:-${MINIO_ROOT_PASSWORD:-}}}}"
  region: "${S3_REGION:-us-east-1}"
  endpoint: "${S3_ENDPOINT:-${MINIO_ENDPOINT:-http://master-minio:9000}}"
  bucket: "${S3_BUCKET:-${MINIO_BUCKET:-live-class-recordings}}"
  force_path_style: true
EOF
fi

# Clean tmp and initialize PulseAudio required by Chromium/GStreamer egress pipeline
rm -rf /home/egress/tmp/* /var/run/pulse /var/lib/pulse /home/egress/.config/pulse /home/egress/.cache/xdgr/pulse
pulseaudio -D --exit-idle-time=-1 --disallow-exit

echo "Starting SHAMIIT Master LiveKit Egress Service..."
exec egress --config /tmp/egress.yaml
