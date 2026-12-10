#!/usr/bin/env bash
# The main site's image as deployed: the carrel service of compose.yaml on a
# fresh volume. It must start, write its database, send an unsigned agent to
# sign in, refuse a request for another name, and take a root password. ci
# runs it with the image loaded as ghcr.io/zyx-tw/carrel-site:ci.
set -euo pipefail
export CARREL_AUTH_VERSION=ci CARREL_AUTH_URL=http://127.0.0.1 CARREL_AUTH_DB_PASSWORD=ci \
  CARREL_AUTH_ADMIN_CLIENT_SECRET=ci CARREL_SITE_BIND=127.0.0.1 CARREL_SITE_PORT=3997
# A project of its own: cleanup never reaches a stack running on this host.
export COMPOSE_PROJECT_NAME=carrel-site-smoke
trap 'docker compose logs --tail 40 carrel; docker compose down -v' EXIT
base=http://127.0.0.1:3997
docker compose up -d --no-deps carrel
for _ in $(seq 30); do
  curl -so /dev/null "$base/" && break
  sleep 1
done
site=(-H 'Host: carrel.zyx.tw')
# The agent learns where to sign in.
meta=$(curl -fsS "${site[@]}" "$base/.well-known/oauth-protected-resource/mcp")
grep -q '"resource":"https://carrel.zyx.tw/mcp"' <<<"$meta"
# Carrel accounts: the site's own authorization server, under /accounts.
grep -q '"authorization_servers":\["https://carrel.zyx.tw/accounts"\]' <<<"$meta"
# No token: 401 and a pointer to that metadata.
head=$(curl -s -o /dev/null -D - "${site[@]}" -X POST "$base/mcp")
grep -q '^HTTP/1.1 401' <<<"$head"
grep -qi '^www-authenticate: Bearer resource_metadata="https://carrel.zyx.tw/.well-known/oauth-protected-resource/mcp"' <<<"$head"
# Another name: refused.
status=$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: evil.example' "$base/")
test "$status" = 400
# The database is on the volume, so the nonroot user can write there.
logs=$(docker compose logs carrel)
grep -q carrel_started <<<"$logs"
docker run --rm -v carrel-site-smoke_carrel:/data debian:13-slim test -s /data/carrel.db
# Carrel accounts: no sign-in until root has a password, set as on VM 117.
pw=$(head -c 18 /dev/urandom | base64)
account=$(printf '%s\n' "$pw" | docker compose exec -T carrel /usr/local/bin/carrel -config /etc/carrel/config.json -root-password)
grep -q '"username":"root"' <<<"$account"
grep -q '"admin":true' <<<"$account"
# The sign-in page is the site's own (400 without a request to sign in for).
curl -sS "${site[@]}" "$base/accounts/signin" | grep -q '<title>Sign in</title>'
echo 'site smoke passed'
