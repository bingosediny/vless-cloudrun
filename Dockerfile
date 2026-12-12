# VLESS + WebSocket container for Cloud Run.
# Cloud Run terminates TLS and forwards plain HTTP/1.1 (WebSocket) to this container.
FROM alpine:3.22 AS fetch
ARG XRAY_VERSION=26.11.9
RUN apk add --no-cache curl unzip \
 && curl -fsSL -o /tmp/xray.zip "https://github.com/XTLS/Xray-core/releases/download/v${XRAY_VERSION}/Xray-linux-64.zip" \
 && unzip -q /tmp/xray.zip -d /out

FROM alpine:3.22
ARG XRAY_VERSION=26.11.9
LABEL org.opencontainers.image.title="vless-cloudrun" \
      org.opencontainers.image.description="VLESS over WebSocket for Google Cloud Run" \
      org.opencontainers.image.version="${XRAY_VERSION}" \
      org.opencontainers.image.licenses="MPL-2.0"
RUN apk add --no-cache ca-certificates \
 && adduser -D -H -u 10001 xray
COPY --from=fetch /out/xray /usr/local/bin/xray
COPY entrypoint.sh /entrypoint.sh
RUN chmod 0755 /entrypoint.sh
ENV PORT=8080 \
    WS_PATH=/ws
USER 10001
EXPOSE 8080
ENTRYPOINT ["/entrypoint.sh"]
