#!/usr/bin/env bash
# The image as deployed: compose.yaml with throwaway secrets, the realm applied
# twice, then the sign-in page, a sign-in through a stand-in provider, the
# closed doors and a database dump. ci runs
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
# Google's email counts as proven, GitHub's does not.
trust=$(docker compose exec -T db psql -U keycloak -d keycloak -Atc 'select provider_alias, trust_email from identity_provider order by 1' </dev/null | tr '\n' ' ')
test "$trust" = 'github|f google|t '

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
if grep -q 'login-reset-password.ftl' <<<"$reset"; then echo 'the reset page is drawn' >&2; exit 1; fi

# What the realm job set, read from the database: no required action is on,
# no client takes a password grant, the sign-in flow is this repository's.
sql() { docker compose exec -T db psql -U keycloak -d keycloak -Atc "$1" </dev/null; }
test "$(sql "select count(*) from required_action_provider p join realm r on r.id = p.realm_id where r.name = 'carrel' and (p.enabled or p.default_action)")" = 0
test "$(sql "select count(*) from client c join realm r on r.id = c.realm_id where r.name = 'carrel' and c.direct_access_grants_enabled")" = 0
test "$(sql "select f.alias from realm r join authentication_flow f on f.id = r.browser_flow where r.name = 'carrel'")" = 'carrel browser'
test "$(sql "select f.alias from realm r join authentication_flow f on f.id = r.direct_grant_flow where r.name = 'carrel'")" = 'carrel password grant'
test "$(sql "select f.alias from realm r join realm_attribute a on a.realm_id = r.id and a.name = 'firstBrokerLoginFlowId' join authentication_flow f on f.id = a.value where r.name = 'carrel'")" = 'carrel first login'
test "$(sql "select access_code_lifespan from realm where name = 'carrel'")" = 300

# The rule end to end: a realm stands in for the providers, a person signs in
# through it, and every typed way in is refused.
password=$(openssl rand -hex 12)
docker compose run --rm -T -e BASE="$base" -e PASSWORD="$password" --entrypoint /bin/bash realm -s < deploy/smoke-standin.sh
BASE="$base" PASSWORD="$password" python3 deploy/smoke-sign-in.py

# The Carrel claims, through a client made now, as a Carrel site's would be:
# none until an admin approves ada (Carrel refuses a token without groups),
# then the group and the Carrel name. A
# name outside the SSH principal pattern is refused.
admin() { # a kcadm script on stdin, run inside the image
  { printf '%s\n' 'set -euo pipefail; kc=/opt/keycloak/bin/kcadm.sh; export KCADM_CONFIG=/tmp/k' \
      '$kc config credentials --server http://keycloak:8080 --realm master --client "$KC_BOOTSTRAP_ADMIN_CLIENT_ID" --secret "$KC_BOOTSTRAP_ADMIN_CLIENT_SECRET" >/dev/null 2>&1' \
      'id=$($kc get users -r carrel -q exact=true -q username=ada --fields id --format csv --noquotes)'
    cat; } | docker compose run --rm -T -e BASE="$base" --entrypoint /bin/bash realm -s
}
# A mapper on a provider could write carrel_username from the provider's
# claims. The realm job removes every one.
admin <<'EOF'
$kc create identity-provider/instances/github/mappers -r carrel -s name=planted -s identityProviderAlias=github \
  -s identityProviderMapper=github-user-attribute-mapper -s config.jsonField=login -s config.userAttribute=carrel_username -s config.syncMode=FORCE
EOF
# A main-site client left in a bad state: the built-in browser flow (which
# takes a typed password), the device grant on, the carrel scope optional.
# The realm job brings it back.
admin <<'EOF'
c=$($kc get clients -r carrel -q clientId=carrel-mcp --fields id --format csv --noquotes)
$kc update clients/$c -r carrel -s 'redirectUris=["https://evil.example/*"]' -s 'attributes."oauth2.device.authorization.grant.enabled"=true'
f=$($kc get authentication/flows -r carrel --fields id,alias --format csv --noquotes | while IFS=, read -r i a; do if [ "$a" = browser ]; then echo "$i"; fi; done)
$kc update clients/$c -r carrel -s "authenticationFlowBindingOverrides.browser=$f"
s=$($kc get client-scopes -r carrel --fields id,name --format csv --noquotes | while IFS=, read -r i n; do if [ "$n" = carrel ]; then echo "$i"; fi; done)
$kc delete clients/$c/default-client-scopes/$s -r carrel
$kc update clients/$c/optional-client-scopes/$s -r carrel
$kc create client-scopes/$s/protocol-mappers/models -r carrel -s name=audience -s protocol=openid-connect -s protocolMapper=oidc-audience-mapper \
  -s 'config."included.custom.audience"=carrel-mcp' -s 'config."access.token.claim"=true'
EOF
out=$(docker compose run --rm realm)
grep -q 'provider github: removed mapper' <<<"$out"
test "$(sql "select count(*) from identity_provider_mapper m join realm r on r.id = m.realm_id where r.name = 'carrel'")" = 0

# The main site's client, after a second realm run: public, the code flow
# only, PKCE, one callback, and the carrel scope by default.
main_client="from client c join realm r on r.id = c.realm_id where r.name = 'carrel' and c.client_id = 'carrel-mcp'"
test "$(sql "select c.public_client, c.standard_flow_enabled, c.implicit_flow_enabled, c.direct_access_grants_enabled, c.service_accounts_enabled $main_client")" = 't|t|f|f|f'
test "$(sql "select string_agg(u.value, ' ') from redirect_uris u where u.client_id = (select c.id $main_client)")" = 'https://carrel.zyx.tw/oauth/callback'
test "$(sql "select a.value from client_attributes a where a.name = 'pkce.code.challenge.method' and a.client_id = (select c.id $main_client)")" = S256
test "$(sql "select a.value from client_attributes a where a.name = 'post.logout.redirect.uris' and a.client_id = (select c.id $main_client)")" = 'https://carrel.zyx.tw/'
test "$(sql "select c.base_url $main_client")" = 'https://carrel.zyx.tw/'
test "$(sql "select count(*) from client_scope_client l join client_scope s on s.id = l.scope_id where s.name = 'carrel' and l.default_scope and l.client_id = (select c.id $main_client)")" = 1
test "$(sql "select count(*) from client_scope_client l join client_scope s on s.id = l.scope_id where s.name = 'carrel' and not l.default_scope and l.client_id = (select c.id $main_client)")" = 0
test "$(sql "select count(*) from client_auth_flow_bindings b where b.client_id = (select c.id $main_client)")" = 0
# The audience is the client's own mapper; the old one on the shared scope is gone.
test "$(sql "select count(*) from protocol_mapper m join client_scope s on s.id = m.client_scope_id where s.name = 'carrel' and m.name = 'audience'")" = 0
test "$(sql "select m.protocol_mapper_name from protocol_mapper m where m.name = 'audience' and m.client_id = (select c.id $main_client)")" = oidc-audience-mapper
test "$(sql "select a.value from client_attributes a where a.name = 'oauth2.device.authorization.grant.enabled' and a.client_id = (select c.id $main_client)")" = false
# Another callback is refused at the start; without PKCE the code never comes.
auth="$base/realms/carrel/protocol/openid-connect/auth?client_id=carrel-mcp&response_type=code&scope=openid"
test "$(curl -s -o /dev/null -w '%{http_code}' "$auth&redirect_uri=https://evil.example/oauth/callback")" = 400
curl -s -o /dev/null -w '%{redirect_url}' "$auth&redirect_uri=https://carrel.zyx.tw/oauth/callback" | grep -q 'error=invalid_request'

admin <<'EOF'
$kc create clients -r carrel -s clientId=carrel-smoke -s publicClient=true -s standardFlowEnabled=true \
  -s directAccessGrantsEnabled=false -s "redirectUris=[\"$BASE/realms/carrel/account/\"]" \
  -s 'attributes."pkce.code.challenge.method"=S256'
EOF
BASE="$base" PASSWORD="$password" CLIENT=carrel-smoke CLAIMS='{"groups": null, "carrel_username": null, "audience": ["account"]}' python3 deploy/smoke-sign-in.py
if admin <<'EOF' 2>/dev/null
$kc update users/$id -r carrel -s 'attributes.carrel_username=["Ada@x"]'
EOF
then echo 'a Carrel name outside the pattern was taken' >&2; exit 1; fi
# The approval block from AGENTS.md, as an admin runs it: approve, promote,
# take access away. Each run prints the groups ada is left in.
approve() { # account, name, site, members or admins or none
  sed -n '/^## Approve a person/,/^## /p' AGENTS.md | sed -n '/^```sh$/,/^```$/p' | sed '1d;$d' |
    sed "s|^account=<account name>; name=<carrel name>; site=main; to=.*|account=$1; name=$2; site=$3; to=$4|" | bash
}
test "$(approve ada ada main members)" = /carrel-members
BASE="$base" PASSWORD="$password" CLIENT=carrel-smoke CLAIMS='{"groups": ["/carrel-members"], "carrel_username": "ada", "audience": ["account"]}' python3 deploy/smoke-sign-in.py
test "$(approve ada ada main admins)" = /carrel-admins
test -z "$(approve ada ada main none)"
BASE="$base" PASSWORD="$password" CLIENT=carrel-smoke CLAIMS='{"groups": null, "carrel_username": "ada", "audience": ["account"]}' python3 deploy/smoke-sign-in.py

# A lab's site (realm/labs): its own client and groups. Its token names
# only its own client as the audience, the main site's only the main site:
# a token one site receives is refused at another (Carrel checks aud and azp).
lab_client="from client c join realm r on r.id = c.realm_id where r.name = 'carrel' and c.client_id = 'carrel-wiselab'"
test "$(sql "select c.public_client, c.standard_flow_enabled, c.implicit_flow_enabled, c.direct_access_grants_enabled, c.service_accounts_enabled $lab_client")" = 't|t|f|f|f'
test "$(sql "select string_agg(u.value, ' ') from redirect_uris u where u.client_id = (select c.id $lab_client)")" = 'https://carrel.wiselabtw.com/oauth/callback'
test "$(sql "select a.value from client_attributes a where a.name = 'pkce.code.challenge.method' and a.client_id = (select c.id $lab_client)")" = S256
test "$(approve ada ada wiselab members)" = /labs/wiselab/members
BASE="$base" PASSWORD="$password" CLIENT=carrel-wiselab REDIRECT=https://carrel.wiselabtw.com/oauth/callback \
  CLAIMS='{"groups": ["/labs/wiselab/members"], "carrel_username": "ada", "audience": ["carrel-wiselab"]}' python3 deploy/smoke-sign-in.py
BASE="$base" PASSWORD="$password" CLIENT=carrel-mcp REDIRECT=https://carrel.zyx.tw/oauth/callback \
  CLAIMS='{"groups": ["/labs/wiselab/members"], "carrel_username": "ada", "audience": ["carrel-mcp"]}' python3 deploy/smoke-sign-in.py
# The main site's approval leaves the lab's group alone, and the other way round.
signin() { # groups as JSON: the full group list ada's next token carries
  BASE="$base" PASSWORD="$password" CLIENT=carrel-mcp REDIRECT=https://carrel.zyx.tw/oauth/callback \
    CLAIMS="{\"groups\": $1, \"carrel_username\": \"ada\", \"audience\": [\"carrel-mcp\"]}" python3 deploy/smoke-sign-in.py
}
test "$(approve ada ada main members)" = /carrel-members
signin '["/carrel-members", "/labs/wiselab/members"]'
test -z "$(approve ada ada wiselab none)"
signin '["/carrel-members"]'
test -z "$(approve ada ada main none)"
signin null

# A bad realm/labs stops the job before it changes anything.
for labs in 'mcp https://evil.example' 'main https://evil.example' 'smoke https://evil.example' \
  $'a https://a.example\na https://b.example' 'a https://a.example/x' 'A https://a.example'; do
  if printf '%s\n' "$labs" | docker compose run --rm -T --entrypoint /bin/bash realm \
    -c 'cat > /tmp/labs && CARREL_LABS=/tmp/labs bash /opt/carrel/realm/apply.sh' >/dev/null 2>&1
  then echo "realm/labs accepted: $labs" >&2; exit 1; fi
done
test "$(sql "select string_agg(u.value, ' ') from redirect_uris u where u.client_id = (select c.id $main_client)")" = 'https://carrel.zyx.tw/oauth/callback'

# A dump taken now holds the realm, and only its owner reads it. The backup
# service is started again so the dump is newer than the realm job.
docker compose exec -T backup sh -c 'rm -f /backups/keycloak-*' </dev/null
docker compose restart backup
for _ in $(seq 90); do
  docker compose exec -T backup sh -c 'ls /backups/keycloak-*.sql.gz' </dev/null >/dev/null 2>&1 && break
  sleep 1
done
# grep reads to the end: with pipefail, grep -q would stop early and fail the pipe.
test "$(docker compose exec -T backup sh -c 'gzip -dc /backups/keycloak-*.sql.gz' </dev/null | grep -c 'carrel first login')" -ge 1
test "$(docker compose exec -T backup sh -c 'stat -c %a /backups/keycloak-*.sql.gz' </dev/null)" = 600
echo smoke ok
