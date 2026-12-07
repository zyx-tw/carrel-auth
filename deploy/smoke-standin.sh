#!/bin/bash
# Test rig for deploy/smoke.sh, run inside the image. A second realm stands in
# for Google and GitHub: realm carrel brokers to it through the same first
# sign-in flow. It also makes the one thing the realm's rule forbids, an
# account with a password, so the smoke test can show the password is refused.
set -euo pipefail
kc=/opt/keycloak/bin/kcadm.sh
export KCADM_CONFIG=/tmp/standin.config
"$kc" config credentials --server http://keycloak:8080 --realm master \
  --client "$KC_BOOTSTRAP_ADMIN_CLIENT_ID" --secret "$KC_BOOTSTRAP_ADMIN_CLIENT_SECRET" >/dev/null 2>&1

"$kc" create realms -s realm=standin -s enabled=true -s duplicateEmailsAllowed=true
"$kc" create clients -r standin -s clientId=carrel -s secret="$PASSWORD" -s publicClient=false -s standardFlowEnabled=true \
  -s "redirectUris=[\"$BASE/realms/carrel/broker/standin/endpoint\"]"
person() { # username, email
  "$kc" create users -r standin -s username="$1" -s email="$2" -s emailVerified=true -s firstName=Test -s lastName=Person -s enabled=true
  "$kc" set-password -r standin --username "$1" --new-password "$PASSWORD"
}
person ada ada@example.test
person eve ada@example.test

"$kc" create identity-provider/instances -r carrel -s alias=standin -s providerId=oidc -s enabled=true -s displayName=Standin \
  -s trustEmail=true -s firstBrokerLoginFlowAlias="carrel first login" \
  -s config.clientId=carrel -s config.clientSecret="$PASSWORD" -s config.clientAuthMethod=client_secret_post \
  -s config.authorizationUrl="$BASE/realms/standin/protocol/openid-connect/auth" \
  -s config.tokenUrl=http://localhost:8080/realms/standin/protocol/openid-connect/token \
  -s config.disableUserInfo=true -s config.validateSignature=false \
  -s config.defaultScope="openid email profile" -s config.syncMode=IMPORT

"$kc" create users -r carrel -s username=typed -s enabled=true
"$kc" set-password -r carrel --username typed --new-password "$PASSWORD"
