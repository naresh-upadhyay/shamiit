#!/bin/sh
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

cat <<EOF > /livekit.yaml
port: ${PORT:-7880}
bind_addresses:
  - ""
rtc:
  tcp_port: ${LIVEKIT_RTC_TCP_PORT:-7981}
  port_range_start: ${LIVEKIT_UDP_START:-50300}
  port_range_end: ${LIVEKIT_UDP_END:-50550}
  use_external_ip: ${USE_EXTERNAL_IP:-true}
  enable_loopback_candidate: true
EOF

if [ ! -z "$REDIS_PASSWORD" ]; then
cat <<EOF >> /livekit.yaml
redis:
  address: "${REDIS_HOST}:${REDIS_PORT}"
  password: "${REDIS_PASSWORD}"
EOF
else
cat <<EOF >> /livekit.yaml
redis:
  address: "${REDIS_HOST}:${REDIS_PORT}"
EOF
fi

cat <<EOF >> /livekit.yaml
keys:
  "${API_KEY}": "${API_SECRET}"
logging:
  level: info
EOF

echo "Starting SHAMIIT Master LiveKit Server on port ${PORT:-7880}..."
exec /livekit-server --config /livekit.yaml
