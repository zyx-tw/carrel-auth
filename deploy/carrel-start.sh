#!/bin/sh
# carrel-deployd (from land) runs this from the release directory on every
# deploy and rollback. It points the Compose stack in /opt/carrel-auth at the
# main site's image in VERSION, reports ready once the site answers, then
# follows its logs. The unit needs Type=notify and NotifyAccess=all.
set -eu

version=$(cat VERSION)
# The release carries the stack's compose.yaml, so the repo is its source.
if [ -f compose.yaml ]; then
  cp compose.yaml /opt/carrel-auth/compose.yaml.new
  mv /opt/carrel-auth/compose.yaml.new /opt/carrel-auth/compose.yaml
fi
cd /opt/carrel-auth

tmp=$(mktemp .env.XXXXXX)
sed "s/^CARREL_AUTH_VERSION=.*/CARREL_AUTH_VERSION=$version/" .env >"$tmp"
chmod --reference=.env "$tmp"
mv "$tmp" .env

# Another stack on the VM may pull at the same moment, and containerd then
# fails a commit now and then; a second try gets it.
for try in 1 2 3; do
  docker compose pull --quiet carrel && break
  [ "$try" = 3 ] && exit 1
  sleep 2
done
# --remove-orphans stops a service a release no longer has (the retired
# Keycloak, its database and its backup job); their volumes stay.
docker compose up -d --remove-orphans carrel
# The site is ready when it answers on its own name; a site that does not
# answer fails the deploy, and the previous release comes back.
bind=$(sed -n 's/^CARREL_SITE_BIND=//p' .env)
port=$(sed -n 's/^CARREL_SITE_PORT=//p' .env)
[ "$bind" = 0.0.0.0 ] && bind=127.0.0.1
for try in $(seq 30); do
  code=$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: carrel.zyx.tw' -X POST "http://$bind:$port/mcp" || true)
  [ "$code" = 401 ] && break
  [ "$try" = 30 ] && { echo "the main site does not answer on $bind:$port" >&2; exit 1; }
  sleep 1
done
systemd-notify --ready
exec docker compose logs -f --since 1s carrel
