# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183

# Two images from one Dockerfile:
#   full (default, last stage): aria2 from the Alpine package, with BitTorrent and Metalink
#   http (--target http):       aria2 built from source without BitTorrent and Metalink

ARG ALPINE_IMAGE=alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf

# ---------------------------------------------------------------------------
# Common runtime: tini, su-exec, scripts and default configuration.
FROM ${ALPINE_IMAGE} AS base

RUN apk add --no-cache ca-certificates su-exec tini \
    # Runtime config lives here; sticky and world-writable so `--user` works too.
    && install -d -m 1777 /run/aria2 \
    && install -d -m 755 /etc/aria2

COPY --chmod=755 rootfs/usr/local/bin/ /usr/local/bin/
COPY --chmod=644 rootfs/etc/aria2/aria2.conf /etc/aria2/aria2.conf

ENV PUID=1000 \
    PGID=1000 \
    UMASK=022 \
    HOME=/config

VOLUME ["/config", "/downloads"]

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD ["healthcheck"]

ENTRYPOINT ["/sbin/tini", "--", "entrypoint"]

# ---------------------------------------------------------------------------
# aria2 without BitTorrent, built from the release tarball.
# ARIA2_VERSION should follow the Alpine package's version; CI warns when they differ.
FROM ${ALPINE_IMAGE} AS build-http

# renovate: datasource=github-releases depName=aria2/aria2 extractVersion=^release-(?<version>.+)$
ARG ARIA2_VERSION=1.37.0

# Same libraries as Alpine's package, minus GMP (only BitTorrent's encryption uses it).
RUN apk add --no-cache build-base pkgconf gnutls-dev nettle-dev expat-dev sqlite-dev c-ares-dev zlib-dev

WORKDIR /src
ADD https://github.com/aria2/aria2/releases/download/release-${ARIA2_VERSION}/aria2-${ARIA2_VERSION}.tar.xz \
    aria2.tar.xz

RUN tar -xJf aria2.tar.xz --strip-components=1 \
    && ./configure \
        --prefix=/usr/local \
        --disable-bittorrent \
        --disable-metalink \
        --disable-nls \
        --without-libgmp \
        --with-ca-bundle=/etc/ssl/certs/ca-certificates.crt \
    && make -j"$(nproc)" \
    && install -D -m 755 -s src/aria2c /out/usr/local/bin/aria2c \
    # Runtime libraries the binary links to, as apk "so:" dependencies.
    && scanelf --needed --nobanner --format '%n#p' /out/usr/local/bin/aria2c \
        | tr ',' '\n' | sort -u | sed 's/^/so:/' > /out/runtime-deps

# ---------------------------------------------------------------------------
FROM base AS http

COPY --from=build-http /out/runtime-deps /tmp/runtime-deps
RUN apk add --no-cache $(cat /tmp/runtime-deps) && rm /tmp/runtime-deps
COPY --from=build-http /out/usr/local/bin/aria2c /usr/local/bin/aria2c

# Default configuration without the BitTorrent sections.
RUN sed -i '/^## BitTorrent/,/^## Logging/{/^## Logging/!d}' /etc/aria2/aria2.conf \
    && ! grep -Eq '^(bt-|dht-|enable-dht|seed-|listen-port|follow-torrent|enable-peer-exchange)' /etc/aria2/aria2.conf

EXPOSE 6800/tcp

# ---------------------------------------------------------------------------
FROM base AS full

RUN apk add --no-cache aria2

EXPOSE 6800/tcp 6888/tcp 6888/udp
