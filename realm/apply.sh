#!/bin/bash
# Brings the realm to the state this repository describes. It runs after every
# deploy and changes nothing when the realm already matches.
#
# The realm's rule: an account comes only from Google or GitHub. Nobody types
# a name, an email or a password here, so nobody can claim someone else's.
set -euo pipefail

realm=${CARREL_AUTH_REALM:-carrel}
flow="carrel first login"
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
"$kc" update "realms/$realm" \
  -s displayName="${CARREL_AUTH_NAME:-Carrel}" -s loginTheme=carrel -s internationalizationEnabled=false \
  -s registrationAllowed=false -s resetPasswordAllowed=false -s rememberMe=false \
  -s registrationEmailAsUsername=false -s editUsernameAllowed=false \
  -s loginWithEmailAllowed=false -s duplicateEmailsAllowed=false -s verifyEmail=false \
  -s sslRequired=external
"$kc" update users/profile -r "$realm" -f /opt/carrel/realm/profile.json >/dev/null

# The first sign-in from a provider makes the account, or stops when the name
# or the email is taken. Keycloak's stock flow would ask the person to review
# a profile or to link accounts, and both let them type an identity.
if ! "$kc" get authentication/flows -r "$realm" --fields alias --format csv --noquotes | grep -qx "$flow"; then
  "$kc" create authentication/flows -r "$realm" -s alias="$flow" -s providerId=basic-flow -s topLevel=true -s builtIn=false \
    -s description="Create the account, or stop when its name or email is taken"
  "$kc" create "authentication/flows/${flow// /%20}/executions/execution" -r "$realm" -s provider=idp-create-user-if-unique
fi
execution=$("$kc" get "authentication/flows/${flow// /%20}/executions" -r "$realm" --fields id --format csv --noquotes | head -n 1)
printf '{"id":"%s","requirement":"REQUIRED"}' "$execution" > /tmp/execution.json
"$kc" update "authentication/flows/${flow// /%20}/executions" -r "$realm" -f /tmp/execution.json

# One provider per pair of credentials in the environment.
# trustEmail decides whether the provider's email counts as proven. Google says so
# in its email_verified claim and Keycloak follows that claim. Keycloak's GitHub
# provider takes the primary email without reading GitHub's "verified" field, so
# an email from GitHub stays unproven here.
provider() { # alias, display name, client id, client secret, scope, place on the page, trust the email
  [ -n "$3" ] || { echo "provider $1: no client id, left as it is"; return 0; }
  "$kc" get "identity-provider/instances/$1" -r "$realm" --fields alias >/dev/null 2>&1 ||
    "$kc" create identity-provider/instances -r "$realm" -s alias="$1" -s providerId="$1" -s config.clientId="$3" -s config.clientSecret="$4"
  "$kc" update "identity-provider/instances/$1" -r "$realm" \
    -s enabled=true -s displayName="$2" -s trustEmail="$7" -s storeToken=false \
    -s firstBrokerLoginFlowAlias="$flow" \
    -s config.clientId="$3" -s config.clientSecret="$4" -s config.defaultScope="$5" -s config.syncMode=IMPORT \
    -s config.guiOrder="$6"
}
provider google Google "${GOOGLE_CLIENT_ID:-}" "${GOOGLE_CLIENT_SECRET:-}" "openid email profile" 1 true
provider github GitHub "${GITHUB_CLIENT_ID:-}" "${GITHUB_CLIENT_SECRET:-}" "user:email" 2 false

echo "realm $realm applied"
