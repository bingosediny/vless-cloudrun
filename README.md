# vless-cloudrun

VLESS (Xray-core) over WebSocket, packaged as a container for **Google Cloud Run**.

Cloud Run only accepts HTTP(S) traffic and terminates TLS itself, so this container
speaks plain HTTP/1.1 WebSocket on `$PORT`. You get a managed HTTPS hostname and a
`vless://` link your client can import.

The published image reference looks like:

```
docker.io/bingosediny/vless-cloudrun:latest
```

---

## البدء السريع

1. انشر الصورة (GitHub Actions أو `docker build` + `docker push`).
2. في Cloud Run: **Deploy container** ← *Deploy one revision from an existing container image* ← الصق `docker.io/bingosediny/vless-cloudrun:latest`.
3. حط `UUID` (سر) و`WS_PATH=/ws`، وفعّل *Allow public access*، وخلي timeout = 3600.
4. ابنِ رابط العميل بالمكان: `vless://UUID@HOST:443?encryption=none&security=tls&sni=HOST&fp=chrome&type=ws&host=HOST&path=%2Fws#cloudrun-vless`

---

## Deploy from the Docker Hub image

This is the shortest path and the one that uses the image reference above.

```bash
gcloud run deploy vless-cloudrun \
  --image docker.io/bingosediny/vless-cloudrun:latest \
  --region us-central1 \
  --allow-unauthenticated \
  --port 8080 \
  --timeout 3600 \
  --session-affinity \
  --max-instances 2 \
  --memory 512Mi \
  --set-env-vars WS_PATH=/ws \
  --set-secrets UUID=vless-uuid:latest
```

Or in the console: Cloud Run -> **Deploy container** -> *Deploy one revision from an
existing container image* -> paste the image reference -> set the environment and the
UUID secret -> *Allow public access* -> Create.

`--allow-unauthenticated` is required: Cloud Run has to accept the connection before
Xray can check the UUID. The UUID is what protects the service.

### Image visibility

Cloud Run deploys **public** Docker Hub images directly. A **private** Docker Hub
repository is not deployable by reference; it needs an Artifact Registry remote
repository configured with Docker Hub credentials, and you deploy from that remote
repository instead. Docker Hub Personal (free) gives unlimited public repositories
and one private repository.

So: keep the repository public if you want the plain `docker.io/...` reference to work
in Cloud Run; make it private only if you are willing to add the Artifact Registry hop.

## Build and publish the image

The GitHub repository can be **private**; only the Docker Hub repository's visibility
matters to Cloud Run.

`.github/workflows/docker-publish.yml` builds `linux/amd64` and pushes on every push to
`main` and on `v*` tags. Add two repository secrets:

- `DOCKERHUB_USERNAME` - your Docker Hub username (this becomes NAMESPACE)
- `DOCKERHUB_TOKEN` - a Docker Hub access token with Read & Write

Or build locally:

```bash
docker build -t bingosediny/vless-cloudrun:latest .
docker push bingosediny/vless-cloudrun:latest
```

`XRAY_VERSION` is a build arg (default `26.11.9`).

Docker Hub's own Automated Builds are deprecated (retired 2027-04-01), which is why the
build runs in Actions.

## Deploy from source instead (optional)

Only useful if the GitHub repository is public. The Cloud Run Button clones the
repository into Cloud Shell, builds the Dockerfile there, pushes the result to
Artifact Registry (`REGION-docker.pkg.dev/PROJECT/cloud-run-source-deploy/SERVICE`) and
deploys that image. It does **not** use Docker Hub.

[![Run on Google Cloud](https://deploy.cloud.run/button.svg)](https://deploy.cloud.run/?git_repo=https://github.com/bingosediny/vless-cloudrun)

Without the button:

```bash
gcloud run deploy vless-cloudrun --source . --region us-central1 \
  --allow-unauthenticated --port 8080 --timeout 3600 --session-affinity \
  --max-instances 2 --memory 512Mi --set-env-vars WS_PATH=/ws
```

## Configuration

| Variable | Default | Meaning |
| --- | --- | --- |
| `PORT` | `8080` | Injected by Cloud Run. Do not change it here. |
| `UUID` | none, **required** | The VLESS user id. The container refuses to start without it and never logs it. |
| `WS_PATH` | `/ws` | WebSocket path. Must start with `/`. |
| `PUBLIC_HOST` | auto-detected | Service host printed at startup. |

### Keeping the UUID secret

Generate one, store it in Secret Manager, and reference it:

```bash
python3 -c 'import uuid;print(uuid.uuid4())'      # or: xray uuid
printf '%s' 'THE-UUID' | gcloud secrets create vless-uuid --data-file=-
gcloud run services update vless-cloudrun --region us-central1 \
  --update-secrets UUID=vless-uuid:latest
```

The container validates the UUID and exits if it is missing or malformed, so a
misconfigured revision fails loudly instead of serving an unauthenticated proxy.

## Client link

Startup logs show the port, the path and the detected host. They deliberately do not
show the UUID or a ready-made link. Build it where you hold the UUID:

```
vless://UUID@HOST:443?encryption=none&security=tls&sni=HOST&fp=chrome&type=ws&host=HOST&path=%2Fws#cloudrun-vless
```

Import it into v2rayNG, Nekoray, sing-box or any VLESS+WS+TLS client.

## Limits worth knowing

- **WebSocket connections are capped by the request timeout**, maximum 60 minutes.
  Set `--timeout 3600` and make sure the client reconnects automatically.
- Scale to zero means a cold start of a few seconds on the first request.
- While a WebSocket is open the instance is active and billed with instance-based
  billing; idle instances scale to zero.
- Published rates for instance-based billing (us-central1, Dec 2026): $0.000018 per
  vCPU-second and $0.000002 per GiB-second, with a monthly free tier of 240,000
  vCPU-seconds and 450,000 GiB-seconds. At 1 vCPU / 512 MiB that is about
  **$0.07 per active hour**, roughly the first 66 active hours free each month.
  Network egress is billed on top of compute.
- Cloud Run gives no raw TCP or UDP, so this cannot serve VLESS over TCP/gRPC/QUIC.
- Xray 26.x warns that the WebSocket transport is deprecated in favour of XHTTP.
  WebSocket is still what Cloud Run supports today (HTTP/1.1 upgrade).
- Keep `--max-instances` low (2 is plenty) so a leaked UUID cannot scale your bill.
- Docker Hub public pulls are cached by Cloud Run for up to an hour; the free plan
  allows 100 pulls/hour when authenticated.

## Security

- Treat the UUID as a password. Anyone who has it can use the service.
- Never commit a real UUID; pass it as a secret or an environment variable.
- The container blocks RFC1918 ranges and the metadata server (`169.254.0.0/16`), so
  the tunnel cannot reach the project's internal endpoints, and it blocks BitTorrent.
- Rotate by setting a new UUID secret and deploying a new revision.

## License

MIT for the container files. Xray-core itself is MPL-2.0.
