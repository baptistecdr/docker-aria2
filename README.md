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
| `/downloads` | Downloaded files. Must be writable by `PUID:PGID`; only an empty folder is handed to that user automatically, existing files are never chowned. |
| `6800/tcp` | JSON-RPC and WebSocket. Do not expose it to the internet without TLS. |
| `6888/tcp+udp` | BitTorrent and DHT. Change with `ARIA2_LISTEN_PORT` and `ARIA2_DHT_LISTEN_PORT`. |

Changing the RPC port? Set `ARIA2_RPC_LISTEN_PORT`; the health check follows it.

## Download speed

The [default configuration](rootfs/etc/aria2/aria2.conf) is tuned for speed:

- **Links (HTTP/FTP):** 16 connections per server, files split into up to 32 parts of at least 4 MiB,
  the fastest mirror preferred, and stalled connections dropped after 30 s and retried.
- **Torrents:** DHT (bootstrapped on first start), peer exchange, local peer discovery,
  a built-in list of long-running public trackers, up to 256 peers per torrent,
  and seeding torrents don't count against the 5 parallel downloads.
- **Disk:** a 64 MiB write cache, and aria2 adjusts the number of parallel downloads to the bandwidth.

What makes the biggest difference is outside aria2:

1. **Forward port 6888 TCP and UDP** on your router to the Docker host. Without incoming connections,
   torrents can only reach some of the peers.
2. **On ext4, xfs or btrfs**, set `ARIA2_FILE_ALLOCATION=falloc` to reserve file space instantly and avoid fragmentation.
3. **On a slow upload link**, cap upload (`ARIA2_MAX_OVERALL_UPLOAD_LIMIT=1M`, about 80 % of your upload speed)
   so it doesn't choke downloads.
4. **On a small device** (Raspberry Pi, NAS), lower `ARIA2_DISK_CACHE` and `ARIA2_BT_MAX_PEERS` if memory or CPU is tight.

The configuration is copied to `/config/aria2.conf` only when that file doesn't exist.
To get a newer default, delete or rename your copy and restart the container.

### BitTorrent trackers

By default the image uses a fixed list of 6 long-running public trackers.

**Automatic updates (opt-in).** Point `BT_TRACKERS_URL` at a maintained list.
[ngosang/trackerslist](https://github.com/ngosang/trackerslist) `trackers_best.txt` (about 20 trackers, checked daily) is a good choice:

```yaml
BT_TRACKERS_URL: https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt
BT_TRACKERS_INTERVAL: 1d
```

| Variable | Default | Description |
|---|---|---|
| `BT_TRACKERS_URL` | | One or more URLs (space-separated) of plain-text lists, one tracker per line. Lists are merged and duplicates removed. |
| `BT_TRACKERS_INTERVAL` | `1d` | How often to refresh: seconds, or a number with `s`, `m`, `h` or `d`. `0` loads the list only at start. |

- The list is loaded at start, then refreshed in the background over RPC, without restarting aria2.
- If a download fails, aria2 keeps its current list and the refresh is retried after 5 minutes.
- Only text is downloaded, never scripts. Each line must be a single `udp://`, `http(s)://` or `wss://` tracker address;
  anything else is dropped, so a list can't change other aria2 settings.
- aria2 only gives a new list to torrents added afterwards. Running torrents keep their trackers.
- When `BT_TRACKERS_URL` is set and loads, it replaces `ARIA2_BT_TRACKER` and the list in `aria2.conf`.

**Fixed list.** Set your own (comma-separated), or an empty value to use DHT and peer exchange only:

```yaml
ARIA2_BT_TRACKER: "udp://tracker.opentrackr.org:1337/announce,udp://open.demonii.com:1337/announce"
```

> [!WARNING]
> aria2 adds these trackers to **every** torrent, including private ones. If you use private trackers,
> set `ARIA2_BT_TRACKER=` (empty) so their torrents aren't announced to public trackers, which most private trackers forbid.

### IPv6

IPv6 is **off by default**: Docker networks have no IPv6 unless you set it up, and aria2 would otherwise
waste time on IPv6 addresses it can never reach.

Turning it on is worth it if your connection has IPv6, especially behind carrier-grade NAT (CGNAT) or when you
can't forward ports: many torrent peers are directly reachable over IPv6, and so are you.

It takes two changes: IPv6 in aria2, and IPv6 in Docker.

**1. Enable it in aria2.** Add to `environment:` (this also works on existing installs, no need to edit `aria2.conf`):

```yaml
ARIA2_DISABLE_IPV6: "false"
ARIA2_ENABLE_DHT6: "true"
```

**2. Give the container IPv6.** Pick one:

<details>
<summary><b>Option A: host networking</b> (simplest)</summary>

aria2 uses the host's addresses directly, IPv4 and IPv6, with no port mapping.

```yaml
services:
  aria2:
    network_mode: host
    # remove the `ports:` section
```

The RPC port (6800) is then reachable on every network the host is on, and only the RPC secret protects it.
To limit it to the host, add `ARIA2_RPC_LISTEN_ALL: "false"`.

</details>

<details>
<summary><b>Option B: a Docker network with IPv6</b></summary>

Needs Linux with Docker Engine 27 or later, which picks an IPv6 subnet automatically.

```yaml
services:
  aria2:
    # keep the `ports:` section; 6888 is then published on IPv6 too
    networks:
      - aria2

networks:
  aria2:
    enable_ipv6: true
```

The container gets a private IPv6 address and Docker translates it, like IPv4.
On older Docker versions, also set a subnet under `ipam.config` (for example `fd00:a2::/64`).

</details>

**3. Let incoming connections in.** Allow TCP and UDP port 6888 over IPv6 in your router or firewall.
IPv6 has no port forwarding: most routers block incoming IPv6 by default, and you open the port for the Docker host's address instead.

**Check it works:**

```bash
docker exec aria2 sh -c 'wget -q -T 10 -O - https://api6.ipify.org; echo'   # prints the IPv6 address the container goes out with
```

`api6.ipify.org` only has an IPv6 address, so this fails if the container has no working IPv6.
Once a torrent is running, `docker exec aria2 netstat -ln | grep 6888` shows aria2 listening on `:::6888`
(aria2 only opens that port while a torrent is active), and `/config/dht6.dat` appears when aria2 stops: the IPv6 DHT found peers.

> [!NOTE]
> On Docker Desktop (macOS, Windows), IPv6 for containers depends on the version and its network settings.
> Option B works on recent versions; run the check above to confirm. Option A only reaches the Docker Desktop VM, not your Mac or PC's network.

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
