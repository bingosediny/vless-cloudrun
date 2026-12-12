#!/bin/sh
# Cloud Run entrypoint: VLESS over WebSocket. TLS is terminated by Cloud Run.
# The VLESS UUID is required and is never written to the logs.
set -eu

PORT="${PORT:-8080}"
WS_PATH="${WS_PATH:-/ws}"
CONFIG=/tmp/config.json

case "$WS_PATH" in
  /*) ;;
  *) WS_PATH="/$WS_PATH" ;;
esac

if ! printf '%s' "$WS_PATH" | grep -Eq '^/[A-Za-z0-9._~/-]*$'; then
  echo "WS_PATH must look like /ws (letters, digits, . _ ~ / -)" >&2
  exit 1
fi

if [ -z "${UUID:-}" ]; then
  echo "UUID is not set. Provide a UUID through the environment (Cloud Run secret or env var)." >&2
  echo "Generate one with: xray uuid   (or: python3 -c 'import uuid;print(uuid.uuid4())')" >&2
  exit 1
fi

if ! printf '%s' "$UUID" | grep -Eiq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'; then
  echo "UUID is not a valid UUID. Refusing to start." >&2
  exit 1
fi

umask 077
cat > "$CONFIG" <<EOF
{
  "log": { "loglevel": "warning", "access": "none" },
  "inbounds": [
    {
      "listen": "0.0.0.0",
      "port": ${PORT},
      "protocol": "vless",
      "settings": {
        "clients": [ { "id": "${UUID}" } ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "ws",
        "security": "none",
        "wsSettings": { "path": "${WS_PATH}", "maxEarlyData": 2048 }
      },
      "sniffing": { "enabled": true, "destOverride": [ "http", "tls", "quic" ] }
    }
  ],
  "outbounds": [
    { "protocol": "freedom", "tag": "direct" },
    { "protocol": "blackhole", "tag": "block" }
  ],
  "routing": {
    "domainStrategy": "IPIfNonMatch",
    "rules": [
      {
        "type": "field",
        "ip": [ "127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "::1/128", "fc00::/7", "fe80::/10" ],
        "outboundTag": "block"
      },
      { "type": "field", "protocol": [ "bittorrent" ], "outboundTag": "block" }
    ]
  }
}
EOF

HOST="${PUBLIC_HOST:-}"
if [ -z "$HOST" ] && [ -n "${K_SERVICE:-}" ]; then
  PROJECT_NUMBER="$(wget -q -O - --header='Metadata-Flavor: Google' http://metadata.google.internal/computeMetadata/v1/project/numeric-project-id 2>/dev/null || true)"
  REGION="$(wget -q -O - --header='Metadata-Flavor: Google' http://metadata.google.internal/computeMetadata/v1/instance/region 2>/dev/null | sed 's#.*/##' || true)"
  if [ -n "$PROJECT_NUMBER" ] && [ -n "$REGION" ]; then
    HOST="${K_SERVICE}-${PROJECT_NUMBER}.${REGION}.run.app"
  fi
fi

echo "=================================================="
echo " VLESS over WebSocket is up"
echo "   port : ${PORT}"
echo "   path : ${WS_PATH}"
if [ -n "$HOST" ]; then
  echo "   host : ${HOST}"
else
  echo "   host : (not detected - copy the service URL from the Cloud Run page)"
fi
echo "   UUID : supplied, not logged"
echo ""
echo " Build your client link locally with the UUID you hold:"
echo "   vless://<UUID>@<host>:443?encryption=none&security=tls&sni=<host>&fp=chrome&type=ws&host=<host>&path=<url-encoded path>#cloudrun-vless"
echo "=================================================="

exec /usr/local/bin/xray run -c "$CONFIG"
