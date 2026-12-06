#!/usr/bin/env bash
# The image as deployed: compose.yaml with throwaway secrets, the realm applied
# twice, then the sign-in page, the closed doors and a database dump. ci runs
# it with the image loaded as ghcr.io/zyx-tw/carrel-auth:ci.
set -euo pipefail
trap 'docker compose logs --tail 80; docker compose --profile job down -v; rm -rf backups' EXIT
base=http://127.0.0.1:3998
sed -e 's/^CARREL_AUTH_VERSION=.*/CARREL_AUTH_VERSION=ci/' \
  -e "s|^CARREL_AUTH_URL=.*|CARREL_AUTH_URL=$base|" -e "s|^CARREL_AUTH_ADMIN_URL=.*|CARREL_AUTH_ADMIN_URL=$base|" \
  -e 's/^CARREL_AUTH_PORT=.*/CARREL_AUTH_PORT=3998/' \
  -e "s/^CARREL_AUTH_DB_PASSWORD=.*/CARREL_AUTH_DB_PASSWORD=$(openssl rand -hex 16)/" \
  -e "s/^CARREL_AUTH_ADMIN_CLIENT_SECRET=.*/CARREL_AUTH_ADMIN_CLIENT_SECRET=$(openssl rand -hex 16)/" \
  -e 's/^GOOGLE_CLIENT_ID=.*/GOOGLE_CLIENT_ID=ci/' -e 's/^GOOGLE_CLIENT_SECRET=.*/GOOGLE_CLIENT_SECRET=ci/' \
  -e 's/^GITHUB_CLIENT_ID=.*/GITHUB_CLIENT_ID=ci/' -e 's/^GITHUB_CLIENT_SECRET=.*/GITHUB_CLIENT_SECRET=ci/' .env.example > .env
mkdir -p backups && chmod 777 backups
docker compose up -d --wait db keycloak backup
docker compose run --rm realm
# A second run finds the realm as it left it.
again=$(docker compose run --rm realm)
grep -q 'realm carrel applied' <<<"$again"

auth="$base/realms/carrel/protocol/openid-connect/auth?client_id=account-console&response_type=code&scope=openid&redirect_uri=$base/realms/carrel/account/&code_challenge=$(openssl rand -hex 32)&code_challenge_method=S256"
page=$(curl -fsS "$auth")
# The sign-in page is this repository's theme and offers both providers.
grep -q 'themeName = "carrel"' <<<"$page"
grep -q 'pageId = "login.ftl"' <<<"$page"
grep -q '"alias": *"google"' <<<"$page"
grep -q '"alias": *"github"' <<<"$page"
# Google comes first.
test "$(grep -o '"alias": *"[a-z]*"' <<<"$page" | head -n 1 | grep -c google)" = 1
# Its script and its font come from the theme, not from another host.
script=$(grep -o '/resources/[^"]*/login/carrel/dist/assets/[^"]*\.js' <<<"$page" | head -n 1)
curl -fsS -o /dev/null "$base$script"

# Nobody signs up or resets a password here.
test "$(curl -s -o /dev/null -w '%{http_code}' "${auth/openid-connect\/auth/openid-connect/registrations}")" = 400
reset=$(curl -s "$base/realms/carrel/login-actions/reset-credentials?client_id=account-console")
! grep -q 'login-reset-password.ftl' <<<"$reset"

# The first dump of the database is on disk and holds the realm.
for _ in $(seq 90); do ls backups/keycloak-*.sql.gz >/dev/null 2>&1 && break; sleep 1; done
# grep reads to the end: with pipefail, grep -q would stop early and fail the pipe.
test "$(gzip -dc backups/keycloak-*.sql.gz | grep -c 'carrel first login')" -ge 1
echo smoke ok
