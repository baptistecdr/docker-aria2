<h3 align="center">docker-aria2</h3>
<p align="center">
    A small, non-root <a href="https://aria2.github.io/">aria2</a> Docker image on Alpine Linux, tuned for download speed.
    <br>
    <a href="https://github.com/baptistecdr/docker-aria2/issues/new">Report bug</a>
    ·
    <a href="https://github.com/baptistecdr/docker-aria2/issues/new">Request feature</a>
</p>

<div align="center">

[![Docker](https://github.com/baptistecdr/docker-aria2/actions/workflows/docker.yml/badge.svg)](https://github.com/baptistecdr/docker-aria2/actions/workflows/docker.yml)

</div>

## Features

- aria2 from Alpine's package; nothing is downloaded or run from the internet at startup
- An `http` image with aria2 compiled from the official release without BitTorrent, for HTTP(S)/FTP downloads only
- Runs as a non-root user (`PUID`/`PGID`, or Docker's `--user`) and refuses to start without an RPC secret
- Any aria2 option can be set with an `ARIA2_*` environment variable; your `/config/aria2.conf` is never rewritten
- [Default configuration](rootfs/etc/aria2/aria2.conf) tuned for speed: 16 connections per server, DHT, peer exchange
  and a built-in list of public trackers
- Optional automatic tracker list updates, without restarting aria2
- `linux/amd64`, `linux/arm64` and `linux/arm/v7` images, rebuilt weekly for security updates

## Quick start

```bash
openssl rand -hex 24 > rpc_secret.txt
docker compose up -d
```

With this repository's [compose.yaml](compose.yaml), the RPC endpoint is `http://127.0.0.1:6800/jsonrpc` and the
secret is in `rpc_secret.txt`. Use it with a client such as
[Aria2 Integration](https://github.com/baptistecdr/aria2-integration).

Or with `docker run`:

```bash
docker run -d --name aria2 \
  -e RPC_SECRET=change-me -e PUID=$(id -u) -e PGID=$(id -g) \
  -v "$PWD/config:/config" -v "$PWD/downloads:/downloads" \
  -p 127.0.0.1:6800:6800 -p 6888:6888 -p 6888:6888/udp \
  ghcr.io/baptistecdr/docker-aria2:latest
```

`latest` and `http` follow `main`. To pin a version, use a
[release](https://github.com/baptistecdr/docker-aria2/releases) tag such as `1.0.0` or `1.0.0-http`; each release
lists its digests.

### Without BitTorrent

`ghcr.io/baptistecdr/docker-aria2:http` is aria2 compiled from the same release without BitTorrent and Metalink:
torrents and magnet links are rejected, nothing listens for peers and only port 6800 is used. Settings are the same,
minus the BitTorrent ones (ignored with a warning) and `BT_TRACKERS_URL`.

## Configuration

| Variable | Default | Description |
|---|---|---|
| `RPC_SECRET` | **required**\* | RPC secret (token) |
| `RPC_SECRET_FILE` | | File holding the secret (Docker secrets). Wins over `RPC_SECRET` |
| `ALLOW_NO_RPC_SECRET` | `false` | `true` starts without a secret: **only if RPC isn't reachable** |
| `PUID` / `PGID` | `1000` | User and group aria2 runs as. Ignored with `--user` |
| `UMASK` | `022` | umask for downloaded files |
| `ARIA2_<OPTION>` | | Any [aria2 option](https://aria2.github.io/manual/en/html/aria2c.html#options): `ARIA2_MAX_CONCURRENT_DOWNLOADS=10` sets `max-concurrent-downloads=10` |
| `BT_TRACKERS_URL` | | Space-separated URLs of tracker lists to load and keep up to date (see [Trackers](#trackers)) |
| `BT_TRACKERS_INTERVAL` | `1d` | Tracker list refresh interval (`30m`, `12h`, `1d`…). `0` loads it only at start |

\* Or `RPC_SECRET_FILE`, or `rpc-secret=` in `/config/aria2.conf`.

Settings apply in this order, last wins: `/config/aria2.conf`, `RPC_SECRET`, `ARIA2_*`, then arguments passed to the
container (`docker run … image --max-overall-download-limit=5M`). `aria2.conf` is created on first start only: to get
a newer default, delete it and restart.

| Volume / port | Description |
|---|---|
| `/config` | `aria2.conf`, session and DHT files. Owned by `PUID:PGID` |
| `/downloads` | Downloaded files. Must be writable by `PUID:PGID`; an empty folder is taken over automatically |
| `6800/tcp` | JSON-RPC and WebSocket. **Don't expose it to the internet without TLS** |
| `6888/tcp+udp` | BitTorrent and DHT, full image only. Forward it on your router for faster torrents |

### Tips

- On ext4, xfs or btrfs, set `ARIA2_FILE_ALLOCATION=falloc` to reserve space instantly and avoid fragmentation.
- On a slow upload link, cap upload to about 80 % of it (`ARIA2_MAX_OVERALL_UPLOAD_LIMIT=1M`) so it doesn't choke downloads.
- On a small device, lower `ARIA2_DISK_CACHE` (default `64M`) and `ARIA2_BT_MAX_PEERS` (default `256`).

### Trackers

To keep the tracker list up to date, use a maintained list such as
[ngosang/trackerslist](https://github.com/ngosang/trackerslist):

```yaml
BT_TRACKERS_URL: https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt
```

The list is loaded at start and refreshed over RPC. Only lines that are a single `udp://`, `http(s)://` or `wss://`
tracker are kept, so a list can't change other settings. New lists only apply to torrents added afterwards. On failure,
the current list is kept. For a fixed list, use `ARIA2_BT_TRACKER` (comma-separated).

> [!WARNING]
> aria2 adds these trackers to **every** torrent, private ones included. With private trackers, set
> `ARIA2_BT_TRACKER=` (empty) and leave `BT_TRACKERS_URL` unset.

### IPv6

IPv6 is off by default, as Docker networks don't have it unless configured. To turn it on:

1. Set `ARIA2_DISABLE_IPV6: "false"` (and `ARIA2_ENABLE_DHT6: "true"` for torrents).
2. Give the container IPv6, either with:
   - `network_mode: host` (remove `ports:`; RPC is then reachable on all host networks, add
     `ARIA2_RPC_LISTEN_ALL: "false"` to keep it local), or
   - a Docker network with `enable_ipv6: true` (Docker Engine 27+ on Linux picks the subnet itself).
3. For torrents, allow TCP and UDP port 6888 to the host's IPv6 address in your router or firewall.

Check it with `docker exec aria2 wget -qO- https://api6.ipify.org`, which prints the container's IPv6 address.

## How to build

- Install [Docker](https://docs.docker.com/get-docker/)
- Clone the project
- Run `docker build -t docker-aria2:dev .` (add `--target http` for the image without BitTorrent)
- Run `docker run --rm -e RPC_SECRET=dev -p 6800:6800 docker-aria2:dev`

## Bugs and feature requests

Have a bug or a feature request? Please first search for existing and closed issues. If your problem or idea is not
addressed yet, [please open a new issue](https://github.com/baptistecdr/docker-aria2/issues/new).

## Contributing

Contributions are welcome!

## Thanks to

- https://github.com/aria2/aria2
- https://github.com/ngosang/trackerslist
