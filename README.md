# Mecca Boutique Hotel

The application uses one multi-stage Dockerfile for both local development and
the VPS runtime. Local development runs Vinext with hot reload; production runs
the generated standalone server as a non-root user.

## Local audit

Copy `.env.docker.example` to `.env` and replace the database password and visitor hash secret before any public deployment. The application remains available if the visitor database is temporarily unavailable.

Start only the Mecca Hotel service:

```powershell
docker compose -f compose.yaml -f compose.dev.yaml up -d --build app
```

Open `http://localhost:3000/en`. Follow logs with:

```powershell
docker compose -f compose.yaml -f compose.dev.yaml logs -f app
```

Stop it without removing the dependency cache:

```powershell
docker compose -f compose.yaml -f compose.dev.yaml down
```

## Production parity check

Build and run the same standalone image used by the VPS:

```powershell
docker compose up -d --build app
docker compose ps
```

## VPS deployment

Nginx remains the public TLS endpoint and proxies only to the loopback port.
Use these values in the VPS `.env` file:

```dotenv
MAKKA_BIND_IP=127.0.0.1
MAKKA_PORT=3003
MAKKA_TAG=<git-commit-sha>
```

Deploy only this service from the project directory:

```bash
git pull --ff-only
docker compose build --pull app
docker compose up -d --no-deps app
docker compose ps app
```

The Nginx upstream stays `http://127.0.0.1:3003`. The Compose project name,
service-scoped commands, loopback-only port, health check, bounded logs,
non-root runtime, and restart policy keep deployment isolated from other VPS
applications.

For the visitor counter, Nginx must overwrite the IP header sent to the app:

```nginx
proxy_set_header X-Real-IP $remote_addr;
```

Visitors use an HttpOnly anonymous browser cookie, hashed with HMAC before
storage, matching Hadith Hotel 2. IP addresses are used only for approximate
event geolocation and are never stored in the database. Common crawlers are
excluded. Homepage totals count visit/download events; unique browsers remain
separate. Each metric opens its own cities, regions and countries breakdown.

Apply `db/init/003-metrics-events.sql` before deploying the new app. It preserves
the old visitor baseline and download totals, importing them only once. Test
the functions with `db/tests/metrics-parity.sql`; its test writes roll back.

On this VPS, PostgREST uses host PostgreSQL on port 5433, while the checked-in
Compose default uses its local `db` service. Preserve the VPS Compose override.
The Mecca Docker bridge must be permitted to reach **only** the intended host
database endpoint; a dropped connection makes both metrics endpoints return
503 even when the app container is healthy. For the current network the scoped
rule is:

```bash
ufw allow in on br-2b0fa4df5e6e from 172.20.0.0/16 to 172.17.0.1 port 5433 proto tcp comment 'makka visitor-api host PostgreSQL'
```

Recheck the bridge/subnet after recreating the Compose network. Do not expose
PostgREST or PostgreSQL publicly to fix metrics connectivity.

The optional `db/seed/initial-52.sql` inserts exactly 52 synthetic visitor/event
records and is safe to rerun. It is deliberately outside automatic migrations.
Their internal `record_source = 'seed:2026-12-02:initial-52'` distinguishes them
from live and imported events; the seed creates no downloads or raw IPs.

## News and event video

News is available at `/en/news`, `/ru/news`, and `/uz/news`. The TITF story uses
the supplied handshake photograph for its thumbnail and opening image, with the
event film embedded in the article. Localized editorial content lives in
`web/app/news.ts`; curated media lives in `web/public/images/news` and
`web/public/videos/news`.

The standalone server does not provide MP4 MIME types or byte-range responses.
For production playback and seeking, install the scoped Nginx media snippet:

```bash
install -m 644 deploy/nginx-news-media.conf /etc/nginx/snippets/makka-news-media.conf
```

Add this line inside the Mecca HTTPS server block and the IP review server
block, alongside their existing proxy location (keep the HTTP-to-HTTPS redirect
server unchanged):

```nginx
include /etc/nginx/snippets/makka-news-media.conf;
```

Validate with `nginx -t`, then reload Nginx. A request to the MP4 with
`Range: bytes=0-1023` should return `206`, `Content-Type: video/mp4`, and a
`Content-Range` header.
