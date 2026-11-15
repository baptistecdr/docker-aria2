# syntax=docker/dockerfile:1

FROM alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf

RUN apk add --no-cache aria2 ca-certificates su-exec tini \
    # Runtime config lives here; sticky and world-writable so `--user` works too.
    && install -d -m 1777 /run/aria2 \
    && install -d -m 755 /etc/aria2

COPY --chmod=755 rootfs/usr/local/bin/ /usr/local/bin/
COPY --chmod=644 rootfs/etc/aria2/aria2.conf /etc/aria2/aria2.conf

ENV PUID=1000 \
    PGID=1000 \
    UMASK=022 \
    HOME=/config

EXPOSE 6800/tcp 6888/tcp 6888/udp

VOLUME ["/config", "/downloads"]

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD ["healthcheck"]

ENTRYPOINT ["/sbin/tini", "--", "entrypoint"]
