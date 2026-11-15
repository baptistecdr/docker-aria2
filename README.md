# docker-aria2

A small [aria2](https://aria2.github.io/) image built on Alpine Linux.

- aria2 comes from the official Alpine package; nothing is downloaded when the container starts.
- Runs as a non-root user (`PUID`/`PGID`, or Docker's `--user`).
- Refuses to start without an RPC secret.
- Your `/config/aria2.conf` is never rewritten: environment settings are applied on top of it at start.
- Images for `linux/amd64`, `linux/arm64` and `linux/arm/v7`, rebuilt weekly for security updates.

## Quick start

```bash
openssl rand -hex 24 > rpc_secret.txt
docker compose up -d
```

The [compose.yaml](compose.yaml) in this repository keeps the RPC port on `127.0.0.1`.
Point a web UI such as AriaNg at `http://<host>:6800/jsonrpc` with the secret from `rpc_secret.txt`.

Or with `docker run`:

```bash
docker run -d --name aria2 \
  -e RPC_SECRET=change-me \
  -e PUID=$(id -u) -e PGID=$(id -g) \
  -v "$PWD/config:/config" -v "$PWD/downloads:/downloads" \
  -p 127.0.0.1:6800:6800 -p 6888:6888 -p 6888:6888/udp \
  ghcr.io/baptistecdr/docker-aria2:latest
```

## Configuration

| Variable | Default | Description |
|---|---|---|
| `RPC_SECRET` | | RPC secret (token). |
| `RPC_SECRET_FILE` | | Path to a file holding the secret, for Docker secrets. Wins over `RPC_SECRET`. |
| `ALLOW_NO_RPC_SECRET` | `false` | Set to `true` to start without a secret. Only do this if RPC is not reachable. |
| `PUID` / `PGID` | `1000` | User and group aria2 runs as. Ignored when the container is started with `--user`. |
| `UMASK` | `022` | umask for downloaded files. |
| `ARIA2_<OPTION>` | | Any [aria2 option](https://aria2.github.io/manual/en/html/aria2c.html#options), upper case with `_` for `-`. `ARIA2_MAX_CONCURRENT_DOWNLOADS=10` sets `max-concurrent-downloads=10`. |

The secret can also be set with `rpc-secret=` in `/config/aria2.conf`.

Order of precedence, last wins: `/config/aria2.conf`, then `RPC_SECRET`/`RPC_SECRET_FILE`,
then `ARIA2_*` variables, then extra arguments passed to the container (`docker run ... image --max-overall-download-limit=5M`).

### Volumes and ports

| Path / port | Purpose |
|---|---|
| `/config` | `aria2.conf` (created on first start), session and DHT files. Owned by `PUID:PGID`. |
| `/downloads` | Downloaded files. Never chowned; it must be writable by `PUID:PGID`. |
| `6800/tcp` | JSON-RPC and WebSocket. Do not expose it to the internet without TLS. |
| `6888/tcp+udp` | BitTorrent and DHT. Change with `ARIA2_LISTEN_PORT` and `ARIA2_DHT_LISTEN_PORT`. |

Changing the RPC port? Set `ARIA2_RPC_LISTEN_PORT`; the health check follows it.

### BitTorrent trackers

No tracker list is fetched automatically. Set one yourself:

```yaml
ARIA2_BT_TRACKER: "udp://tracker.opentrackr.org:1337/announce,udp://open.demonii.com:1337/announce"
```

## Image tags

| Tag | Built from |
|---|---|
| `latest` | `main`, rebuilt weekly |
| `1.2.3`, `1.2` | git tags `v1.2.3` |
| `sha-<commit>` | every published commit |

## Development

```bash
docker build -t docker-aria2:dev .
docker run --rm -e RPC_SECRET=dev -p 6800:6800 docker-aria2:dev
```

CI ([.github/workflows/docker.yml](.github/workflows/docker.yml)) builds and smoke-tests every push and pull request,
and publishes to GHCR from `main`, version tags and the weekly schedule.
