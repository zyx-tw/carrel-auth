#!/bin/bash
# Brings the realm to the state this repository describes. It runs after every
# deploy and changes nothing when the realm already matches.
#
# The realm's rule: an account comes only from Google or GitHub. Nobody types
# a name, an email or a password here, so nobody can claim someone else's.
set -euo pipefail
umask 077

# realm/labs: each lab that runs its own Carrel site on this realm, its name
# and its site's origin, one line each. Every line is checked before anything
# changes. A lab cannot take the main site's client (mcp), its groups (main)
# or the smoke test's client (smoke), nor be listed twice.
names=() origins=()
while read -r lab origin || [ -n "$lab" ]; do
  case $lab in '' | '#'*) continue ;; esac
  [[ $lab =~ ^[a-z][a-z0-9-]{0,30}$ ]] || { echo "realm/labs: $lab is no lab name" >&2; exit 1; }
  case $lab in mcp | main | smoke) echo "realm/labs: $lab is reserved" >&2; exit 1 ;; esac
  [[ " ${names[*]} " != *" $lab "* ]] || { echo "realm/labs: $lab is listed twice" >&2; exit 1; }
  [[ $origin =~ ^https://[a-z0-9.-]+$ ]] || { echo "realm/labs: $origin is no https origin" >&2; exit 1; }
  names+=("$lab") origins+=("$origin")
done < "${CARREL_LABS:-$(dirname "$0")/labs}"

realm=${CARREL_AUTH_REALM:-carrel}
first="carrel first login"
browser="carrel browser"
grant="carrel password grant"
kc=/opt/keycloak/bin/kcadm.sh
export KCADM_CONFIG=${KCADM_CONFIG:-/tmp/kcadm.config}

# A first start reports ready while Keycloak still makes its master realm and
# answers 503 until it is done, so the sign-in is tried for a minute.
for try in $(seq 30); do
  "$kc" config credentials --server "${KEYCLOAK_URL:-http://keycloak:8080}" --realm master \
    --client "$KC_BOOTSTRAP_ADMIN_CLIENT_ID" --secret "$KC_BOOTSTRAP_ADMIN_CLIENT_SECRET" >/dev/null 2>&1 && break
  [ "$try" = 30 ] && { echo "cannot sign in to Keycloak as $KC_BOOTSTRAP_ADMIN_CLIENT_ID" >&2; exit 1; }
  sleep 2
done

"$kc" get "realms/$realm" --fields realm >/dev/null 2>&1 || "$kc" create realms -s realm="$realm" -s enabled=true

# No sign-up form, no password reset, no edits to the name a provider gave.
# Brute force detection stays off: no password opens anything here, and with it
# on, two posts of a wrong password would lock a person out of their provider
# sign-in too, for anyone who knows their name.
"$kc" update "realms/$realm" \
  -s displayName="${CARREL_AUTH_NAME:-Carrel}" -s loginTheme=carrel -s internationalizationEnabled=false \
  -s registrationAllowed=false -s resetPasswordAllowed=false -s rememberMe=false \
  -s registrationEmailAsUsername=false -s editUsernameAllowed=false \
  -s loginWithEmailAllowed=false -s duplicateEmailsAllowed=false -s verifyEmail=false \
  -s bruteForceProtected=false -s sslRequired=external
"$kc" update users/profile -r "$realm" -f /opt/carrel/realm/profile.json >/dev/null

# Flows are made step by step, and a step is added only when it is missing, so
# a run that stopped halfway is finished by the next one.
path() { printf '%s' "${1// /%20}"; }
flow() { # alias, description
  "$kc" get authentication/flows -r "$realm" --fields alias --format csv --noquotes | grep -qx "$1" ||
    "$kc" create authentication/flows -r "$realm" -s alias="$1" -s providerId=basic-flow -s topLevel=true -s builtIn=false -s description="$2"
}
step() { # flow, provider id or sub-flow name: prints the step's id, or nothing
  local id provider name
  while IFS=, read -r id provider name; do
    if [ "$provider" = "$2" ] || [ "$name" = "$2" ]; then printf '%s' "$id"; return 0; fi
  done < <("$kc" get "authentication/flows/$(path "$1")/executions" -r "$realm" --fields id,providerId,displayName --format csv --noquotes)
}
add() { # flow, provider id
  [ -n "$(step "$1" "$2")" ] || "$kc" create "authentication/flows/$(path "$1")/executions/execution" -r "$realm" -s provider="$2"
}
require() { # flow, provider id or sub-flow name, requirement
  local id
  id=$(step "$1" "$2")
  [ -n "$id" ] || { echo "flow $1 has no step $2" >&2; exit 1; }
  printf '{"id":"%s","requirement":"%s"}' "$id" "$3" > /tmp/step.json
  "$kc" update "authentication/flows/$(path "$1")/executions" -r "$realm" -f /tmp/step.json
}

# The first sign-in from a provider makes the account, or stops when the name
# or the email is taken. Keycloak's stock flow would ask the person to review
# a profile or to link accounts, and both let them type an identity.
flow "$first" "Create the account, or stop when its name or email is taken"
add "$first" idp-create-user-if-unique
require "$first" idp-create-user-if-unique REQUIRED

# The sign-in page comes from Keycloak's password form, which also takes a
# posted name and password. The step after it refuses everyone who came that
# way. A sign-in through a provider ends at the provider and never reaches it.
flow "$browser" "A session, or a provider. A typed password is refused"
add "$browser" auth-cookie
add "$browser" identity-provider-redirector
[ -n "$(step "$browser" "$browser page")" ] ||
  "$kc" create "authentication/flows/$(path "$browser")/executions/flow" -r "$realm" \
    -s alias="$browser page" -s type=basic-flow -s provider=registration-page-form -s description="The sign-in page, then a refusal"
add "$browser page" auth-username-password-form
add "$browser page" deny-access-authenticator
require "$browser" auth-cookie ALTERNATIVE
require "$browser" identity-provider-redirector ALTERNATIVE
require "$browser" "$browser page" ALTERNATIVE
require "$browser page" auth-username-password-form REQUIRED
require "$browser page" deny-access-authenticator REQUIRED

# A token for a name and a password: refused for every client, also one made
# later with the grant switched on.
flow "$grant" "No name and password is traded for a token"
add "$grant" deny-access-authenticator
require "$grant" deny-access-authenticator REQUIRED

# A provider added later without a flow of its own gets this one too.
# A code lives 5 minutes, not 1: a Carrel site redeems it only after the person
# has answered its consent page. It stays single use and needs PKCE.
"$kc" update "realms/$realm" -s browserFlow="$browser" -s directGrantFlow="$grant" -s firstBrokerLoginFlow="$first" \
  -s accessCodeLifespan=300

# A signed-in person could ask for a required action by name (kc_action) and
# set a password, a one-time code or a passkey. Every action is off.
while IFS=, read -r action enabled default; do
  [ "$enabled,$default" = false,false ] ||
    "$kc" update "authentication/required-actions/$action" -r "$realm" -s enabled=false -s defaultAction=false
done < <("$kc" get authentication/required-actions -r "$realm" --fields alias,enabled,defaultAction --format csv --noquotes)

# No client trades a name and a password for a token.
while IFS=, read -r id grants; do
  [ "$grants" != true ] || "$kc" update "clients/$id" -r "$realm" -s directAccessGrantsEnabled=false
done < <("$kc" get clients -r "$realm" --fields id,directAccessGrantsEnabled --format csv --noquotes)

# One provider per pair of credentials in the environment. The settings go in
# a file, so the client secret is not on a command line.
#
# trustEmail decides whether the provider's email counts as proven. Google
# says so in its email_verified claim and Keycloak follows that claim.
# Keycloak's GitHub provider takes the primary email without reading GitHub's
# "verified" field, so an email from GitHub stays unproven here.
text() { local v=${1//\\/\\\\}; printf '%s' "${v//\"/\\\"}"; }
provider() { # alias, display name, client id, client secret, scope, place on the page, trust the email
  local at="identity-provider/instances/$1" exists=false
  "$kc" get "$at" -r "$realm" --fields alias >/dev/null 2>&1 && exists=true
  if [ -z "$3" ]; then
    # Without credentials its button would lead to an error.
    if $exists; then "$kc" update "$at" -r "$realm" -s enabled=false; fi
    echo "provider $1: no client id, off"
    return 0
  fi
  printf '{"alias":"%s","providerId":"%s","enabled":true,"displayName":"%s","trustEmail":%s,"storeToken":false,"firstBrokerLoginFlowAlias":"%s","config":{"clientId":"%s","clientSecret":"%s","defaultScope":"%s","syncMode":"IMPORT","guiOrder":"%s"}}' \
    "$1" "$1" "$2" "$7" "$first" "$(text "$3")" "$(text "$4")" "$5" "$6" > /tmp/provider.json
  $exists || "$kc" create identity-provider/instances -r "$realm" -f /tmp/provider.json
  "$kc" update "$at" -r "$realm" -m -f /tmp/provider.json
  rm -f /tmp/provider.json
}
# A provider brings a name and an email, nothing else: any mapper on it is
# removed, so no provider claim can set carrel_username or a group.
no_mappers() { # alias
  local at="identity-provider/instances/$1/mappers" aliases ids id
  # Assignments, not loops over $(...): a failed lookup stops the script.
  aliases=$("$kc" get identity-provider/instances -r "$realm" --fields alias --format csv --noquotes)
  case $'\n'"$aliases"$'\n' in *$'\n'"$1"$'\n'*) ;; *) return 0 ;; esac
  ids=$("$kc" get "$at" -r "$realm" --fields id --format csv --noquotes)
  for id in $ids; do
    "$kc" delete "$at/$id" -r "$realm"
    echo "provider $1: removed mapper $id"
  done
  ids=$("$kc" get "$at" -r "$realm" --fields id --format csv --noquotes)
  if [ -n "$ids" ]; then echo "provider $1: mappers left: $ids" >&2; exit 1; fi
}
provider google Google "${GOOGLE_CLIENT_ID:-}" "${GOOGLE_CLIENT_SECRET:-}" "openid email profile" 1 true
provider github GitHub "${GITHUB_CLIENT_ID:-}" "${GITHUB_CLIENT_SECRET:-}" "user:email" 2 false
no_mappers google
no_mappers github

# Who may use a Carrel site that trusts this realm. Signing in makes an
# account, nothing more: an admin approves a person by adding them to a group
# and giving them a Carrel name (AGENTS.md, "Approve a person"). Carrel refuses
# a token whose groups claim names neither group.

id_of() { # path, name: prints the id of the item with that name, or nothing
  local id name
  while IFS=, read -r id name; do
    if [ "$name" = "$2" ]; then printf '%s' "$id"; return 0; fi
  done < <("$kc" get "$1" -r "$realm" --fields id,name --format csv --noquotes)
  return 0
}
group() { # name
  [ -n "$(id_of groups "$1")" ] || "$kc" create groups -r "$realm" -s name="$1"
}
group carrel-admins
group carrel-members

# The claims a Carrel site reads, in one client scope that every new client
# gets: groups (full paths) and carrel_username, the name an
# admin gave. A provider's name can be an email, which is no SSH principal.
scope_id() { id_of client-scopes "$1"; }
[ -n "$(scope_id carrel)" ] ||
  "$kc" create client-scopes -r "$realm" -s name=carrel -s protocol=openid-connect \
    -s description="Groups and the Carrel name, for Carrel sites" -s 'attributes."include.in.token.scope"=true'
scope=$(scope_id carrel)
"$kc" update "client-scopes/$scope" -r "$realm" -s description="Groups and the Carrel name, for Carrel sites" \
  -s 'attributes."include.in.token.scope"=true'
mapper() { # name, protocol mapper, extra config as JSON members, in the ID token (default true)
  mapper_at "client-scopes/$scope/protocol-mappers/models" "$@"
}
mapper_at() { # mapper list, then the arguments of mapper
  local at=$1 id
  shift
  id=$(id_of "$at" "$1")
  printf '{%s"name":"%s","protocol":"openid-connect","protocolMapper":"%s","config":{%s,"id.token.claim":"%s","access.token.claim":"true","userinfo.token.claim":"true","introspection.token.claim":"true"}}' \
    "${id:+\"id\":\"$id\",}" "$1" "$2" "$3" "${4:-true}" > /tmp/mapper.json
  if [ -n "$id" ]; then "$kc" update "$at/$id" -r "$realm" -f /tmp/mapper.json; else "$kc" create "$at" -r "$realm" -f /tmp/mapper.json; fi
  rm -f /tmp/mapper.json
}
# Full paths: Carrel strips the leading /, so /carrel-admins matches and a
# subgroup elsewhere that happens to be named carrel-admins does not.
mapper groups oidc-group-membership-mapper '"claim.name":"groups","full.path":"true"'
mapper carrel_username oidc-usermodel-attribute-mapper '"user.attribute":"carrel_username","claim.name":"carrel_username","jsonType.label":"String"'
[ -n "$(id_of default-default-client-scopes carrel)" ] || "$kc" update "default-default-client-scopes/$scope" -r "$realm"

client_of() { # clientId: prints the client's id, or nothing
  local id cid
  while IFS=, read -r id cid; do
    if [ "$cid" = "$1" ]; then printf '%s' "$id"; return 0; fi
  done < <("$kc" get clients -r "$realm" --fields id,clientId --format csv --noquotes)
  return 0
}
# A Carrel site's client. The site's own OAuth proxy signs members in with
# this public client, with PKCE: the code comes back only to its callback.
# No role scope: a token for a site carries no realm or account role, so it
# opens nothing but Carrel (not the account console of the person).
# An empty flow override falls back to the realm's flows, which refuse a
# typed password; no device or CIBA grant. Carrel checks that a token names
# this client (OIDCConfig.ClientID) and carries its id as the audience
# (OIDCConfig.Audience): the audience is the client's own, so a token one
# site receives is no use at another.
# A site's sign-out ends the Keycloak session and comes back to the site's
# home page (carrel#1578): that one address is its post logout redirect URI.
site_client() { # clientId, name, origin
  local client
  printf '{"clientId":"%s","name":"%s","enabled":true,"publicClient":true,"protocol":"openid-connect","standardFlowEnabled":true,"implicitFlowEnabled":false,"directAccessGrantsEnabled":false,"serviceAccountsEnabled":false,"fullScopeAllowed":false,"baseUrl":"%s/","redirectUris":["%s/oauth/callback"],"webOrigins":["%s"],"authenticationFlowBindingOverrides":{"browser":"","direct_grant":""},"attributes":{"pkce.code.challenge.method":"S256","oauth2.device.authorization.grant.enabled":"false","oidc.ciba.grant.enabled":"false","post.logout.redirect.uris":"%s/"}}' \
    "$1" "$2" "$3" "$3" "$3" "$3" > /tmp/client.json
  client=$(client_of "$1")
  if [ -n "$client" ]; then "$kc" update "clients/$client" -r "$realm" -f /tmp/client.json; else "$kc" create clients -r "$realm" -f /tmp/client.json; fi
  rm -f /tmp/client.json
  client=$(client_of "$1")
  # Keycloak skips adding a scope the client already has as optional.
  [ -z "$(id_of "clients/$client/optional-client-scopes" carrel)" ] || "$kc" delete "clients/$client/optional-client-scopes/$scope" -r "$realm"
  [ -n "$(id_of "clients/$client/default-client-scopes" carrel)" ] || "$kc" update "clients/$client/default-client-scopes/$scope" -r "$realm"
  # Not in the ID token: there, the audience is the client alone.
  mapper_at "clients/$client/protocol-mappers/models" audience oidc-audience-mapper "\"included.client.audience\":\"$1\"" false
}

# The main site, carrel.zyx.tw.
site_client carrel-mcp Carrel https://carrel.zyx.tw

# Each lab of realm/labs gets the client
# carrel-<name> and the groups /labs/<name>/admins and /labs/<name>/members,
# which mean nothing to the main site or to another lab.
child() { # parent group id, parent path, name: prints the subgroup's id, made if missing
  local id
  # By path: listing the children would page at 10.
  id=$("$kc" get "group-by-path/$2/$3" -r "$realm" --fields id --format csv --noquotes 2>/dev/null || true)
  [ -n "$id" ] || { "$kc" create "groups/$1/children" -r "$realm" -s name="$3" >/dev/null
    id=$("$kc" get "group-by-path/$2/$3" -r "$realm" --fields id --format csv --noquotes); }
  printf '%s' "$id"
}
group labs
labs=$(id_of groups labs)
for i in "${!names[@]}"; do
  lab=${names[$i]}
  site_client "carrel-$lab" "Carrel ($lab)" "${origins[$i]}"
  at=$(child "$labs" labs "$lab")
  child "$at" "labs/$lab" admins >/dev/null
  child "$at" "labs/$lab" members >/dev/null
done

# The audience was once a mapper of the carrel scope, so every client's
# token carried carrel-mcp. Each client has its own now.
old=$(id_of "client-scopes/$scope/protocol-mappers/models" audience)
[ -z "$old" ] || "$kc" delete "client-scopes/$scope/protocol-mappers/models/$old" -r "$realm"

echo "realm $realm applied"
