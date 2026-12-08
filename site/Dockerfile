# The Carrel main site: the carrel binary from a release, checked against
# its SHA-256, with config.json. It runs no machines (no_machines).
FROM debian:13-slim AS fetch
ARG CARREL_VERSION=v0.54.0
ARG CARREL_SHA256=c5f3996403fb731d428e36ff5f84f417c03bbb89dc1aa0fcfa63c6c5a53653fc
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl && rm -rf /var/lib/apt/lists/*
RUN curl -fsSLo /carrel.tar.gz "https://github.com/zyx-tw/carrel/releases/download/$CARREL_VERSION/carrel-$CARREL_VERSION-linux-amd64.tar.gz" \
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
