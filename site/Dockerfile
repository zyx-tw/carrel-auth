# The Carrel main site: the carrel binary from a release, checked against
# its SHA-256, with config.json. The release comes from the public copy
# zyx-tw/carrel-dist (zyx-tw/carrel#1996). It runs no machines (no_machines)
# and signs its operators in with Carrel accounts: the root account
# (zyx-tw/carrel#1680).
FROM debian:13-slim AS fetch
ARG CARREL_VERSION=v0.94.1
ARG CARREL_SHA256=be359c86fd1fdbf6bb80513fb75ff3dc90cf0956ad6befec3b6bb4565363e699
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl && rm -rf /var/lib/apt/lists/*
RUN curl -fsSLo /carrel.tar.gz "https://github.com/zyx-tw/carrel-dist/releases/download/$CARREL_VERSION/carrel-$CARREL_VERSION-linux-amd64.tar.gz" \
  && echo "$CARREL_SHA256  /carrel.tar.gz" | sha256sum -c - \
  && tar -xzf /carrel.tar.gz -C / \
  && install -m 0755 "/carrel-$CARREL_VERSION-linux-amd64/dist/carrel" /carrel \
  && mkdir /data
# Readable by the nonroot user whatever the mode of the checkout.
COPY site/config.json /etc-carrel/config.json
RUN chmod 0755 /etc-carrel && chmod 0444 /etc-carrel/config.json

FROM --platform=linux/amd64 gcr.io/distroless/static-debian12:nonroot
COPY --from=fetch /carrel /usr/local/bin/carrel
# A named volume takes the owner of the directory it mounts over.
COPY --from=fetch --chown=nonroot:nonroot /data /data
COPY --from=fetch /etc-carrel /etc/carrel
VOLUME /data
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/carrel", "-config", "/etc/carrel/config.json", "-listen", ":8080"]
