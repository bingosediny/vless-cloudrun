#!/usr/bin/env bash
# Deploy to Cloud Run, from the Docker Hub image or from source.
#   IMAGE=docker.io/ns/vless-cloudrun:latest ./deploy.sh
#   ./deploy.sh                                   (deploys from source in this directory)
# UUID: pass UUID_SECRET=<secret name> (preferred) or UUID=<uuid>.
# PRINT_LINK=1 also prints the client link locally; it is never written to Cloud Run logs.
set -euo pipefail
SERVICE="${SERVICE:-vless-cloudrun}"
REGION="${REGION:-us-central1}"
WS_PATH="${WS_PATH:-/ws}"

if [ -n "${UUID_SECRET:-}" ]; then
  SECRET_FLAGS=(--set-secrets "UUID=${UUID_SECRET}:latest")
elif [ -n "${UUID:-}" ]; then
  SECRET_FLAGS=(--set-env-vars "UUID=${UUID}")
else
  echo "Set UUID_SECRET (Secret Manager secret name) or UUID first." >&2
  exit 1
fi

if [ -n "${IMAGE:-}" ]; then
  SOURCE_FLAGS=(--image "$IMAGE")
else
  SOURCE_FLAGS=(--source .)
fi

gcloud run deploy "$SERVICE" \
  "${SOURCE_FLAGS[@]}" \
  --region "$REGION" \
  --allow-unauthenticated \
  --port 8080 \
  --timeout 3600 \
  --session-affinity \
  --max-instances 2 \
  --memory 512Mi \
  --set-env-vars "WS_PATH=${WS_PATH}" \
  "${SECRET_FLAGS[@]}"

HOST="$(gcloud run services describe "$SERVICE" --region "$REGION" --format='value(status.url)' | sed 's#https://##')"
echo
echo "Service host: ${HOST}"
if [ "${PRINT_LINK:-0}" = "1" ] && [ -n "${UUID:-}" ]; then
  ENC_PATH="$(printf '%s' "$WS_PATH" | sed 's#/#%2F#g')"
  echo "Client link (local only, not logged by the service):"
  echo "vless://${UUID}@${HOST}:443?encryption=none&security=tls&sni=${HOST}&fp=chrome&type=ws&host=${HOST}&path=${ENC_PATH}#cloudrun-vless"
else
  echo "Build the client link with the UUID you hold:"
  echo "vless://<UUID>@${HOST}:443?encryption=none&security=tls&sni=${HOST}&fp=chrome&type=ws&host=${HOST}&path=${WS_PATH}#cloudrun-vless"
fi
