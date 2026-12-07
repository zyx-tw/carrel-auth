#!/usr/bin/env bash
# The main site's image as deployed: the carrel service of compose.yaml on a
# fresh volume. It must start, write its database, send an unsigned agent to
# sign in, and refuse a request for another name. ci runs it with the image
# loaded as ghcr.io/zyx-tw/carrel-site:ci.
set -euo pipefail
export CARREL_AUTH_VERSION=ci CARREL_AUTH_URL=http://127.0.0.1 CARREL_AUTH_DB_PASSWORD=ci \
  CARREL_AUTH_ADMIN_CLIENT_SECRET=ci CARREL_SITE_PORT=3997
trap 'docker compose logs --tail 40 carrel; docker compose rm -sfv carrel; docker volume rm -f carrel-auth_carrel' EXIT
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
# No token: 401 and a pointer to that metadata.
status=$(curl -s -o /dev/null -w '%{http_code}' "${site[@]}" -X POST "$base/mcp")
test "$status" = 401
# Another name: refused.
status=$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: evil.example' "$base/")
test "$status" = 400
# The database is on the volume, so the nonroot user can write there.
docker compose logs carrel | grep -q carrel_started
docker run --rm -v carrel-auth_carrel:/data debian:13-slim test -s /data/carrel.db
echo 'site smoke passed'
