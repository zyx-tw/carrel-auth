<div align="center">

<h1>carrel-auth</h1>

<p><strong>Sign in to the Carrel main site with Google or GitHub.</strong></p>

[![CI](https://img.shields.io/github/actions/workflow/status/zyx-tw/carrel-auth/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/zyx-tw/carrel-auth/actions)
[![License](https://img.shields.io/github/license/zyx-tw/carrel-auth?style=flat-square)](LICENSE)

</div>

`https://auth.carrel.zyx.tw` is the identity provider of the [Carrel](https://github.com/zyx-tw/carrel) main site: a Keycloak with one realm, a sign-in page in the zyx.tw design, and a rule that an account comes only from Google or GitHub.

## Features

- **Two buttons**: the sign-in page is the site's name, "Sign in with Google" and "Sign in with GitHub".
- **Nothing typed**: there is no sign-up form, no password and no profile to fill in. The name and the email of an account are the ones the provider gave, and only an admin can change them.
- **One account per email**: a second provider that arrives with an email already in use is stopped, and told to sign in the first way.
- **Approved people only**: signing in makes an account and nothing more. A Carrel site lets a person in after an admin adds them to `carrel-members` or `carrel-admins` and gives them a Carrel name.
- **Realm as code**: `realm/apply.sh` brings the realm to the state in this repository after every deploy.
- **A dump a day**: the stack writes a compressed dump of its database every 24 hours and keeps 14 days of them.

## Quick start

```sh
cp .env.example .env    # fill in the secrets and the provider credentials
docker compose up -d --wait db keycloak backup
docker compose run --rm realm
docker compose restart backup    # a first dump that holds the realm
```

Keycloak listens on `127.0.0.1:8080`, and that port also serves the admin console and the master realm. Put a reverse proxy with TLS in front and pass only these paths through it:

```
/realms/carrel/.well-known/*
/realms/carrel/protocol/*
/realms/carrel/login-actions/*
/realms/carrel/broker/*
/resources/*
```

When the port is published on another address than `127.0.0.1`, let only the proxy reach it.

Each provider needs an OAuth app whose callback is `<CARREL_AUTH_URL>/realms/carrel/broker/<google|github>/endpoint`.

## How it works

```mermaid
sequenceDiagram
  participant B as Browser
  participant K as auth.carrel.zyx.tw
  participant P as Google or GitHub
  B->>K: sign-in page
  B->>P: Sign in with ...
  P->>K: who this is
  alt first time, name and email free
    K->>B: account made, signed in
  else email already has an account
    K->>B: stop: sign in the first way
  end
```

- The image is Keycloak with the theme added: `theme/` is a [Keycloakify](https://www.keycloakify.dev) project, built into a jar in the first stage of the `Dockerfile`.
- The first sign-in from a provider runs the flow `carrel first login`, which has one step: make the account if its name and email are free. Keycloak's own flow would offer to review a profile or to link accounts, and both let a person type an identity.
- Keycloak's sign-in page comes from its password form. The theme does not draw the form, and the flow `carrel browser` puts a refusal after it: a posted name and password is refused even when the password is right. A sign-in through a provider ends at the provider and never reaches that step.
- Every required action is off, so a signed-in person cannot add a password, a one-time code or a passkey with `kc_action`. No client takes a password grant, and the realm's grant flow refuses one from a client made later.
- Brute force detection is off on purpose. No password opens anything, and with it on, two wrong passwords posted for a name would lock that person out of their provider sign-in.
- The stop page does not say which name or email is taken.
- Every new client gets the client scope `carrel`. It puts `groups` (full group paths, such as `/carrel-members`; Carrel strips the leading `/`) and `carrel_username` into the tokens. Each Carrel site's client adds its own id as the audience, in the access token only, and carries no roles, so a site's token names that site alone. A Carrel site reads them with `username_claim: carrel_username`, `admin_groups: ["carrel-admins"]` and `member_groups: ["carrel-members"]`.
- The main site, `https://carrel.zyx.tw`, signs in with the client `carrel-mcp`: public, PKCE, one callback (`/oauth/callback`), Carrel's defaults for `client_id` and `audience`.
- The main site itself is the `carrel` service of the same stack: the `carrel` binary of a pinned release (`site/Dockerfile` checks its SHA-256) with `site/config.json`, a control plane with no machines. It listens on `CARREL_SITE_PORT`; the proxy in front serves `carrel.zyx.tw` and keeps `/internal/*` closed. To move to another Carrel release, change `CARREL_VERSION` and `CARREL_SHA256` in `site/Dockerfile`.
- `carrel_username` is a user attribute that only an admin can see or set, and it must match `^[a-z0-9][a-z0-9._-]{0,63}$`. A provider's name can be an email, which is not a valid SSH principal, so the Carrel name is set by hand. The realm job removes every mapper on the Google and GitHub providers, so no provider claim can set it or a group.

## Restore

A dump loads into an empty database. With the stack stopped and the `db` volume new:

```sh
docker compose up -d --wait db
gzip -dc backups/keycloak-<time>.sql.gz | docker compose exec -T db psql -q -v ON_ERROR_STOP=1 -U keycloak -d keycloak
docker compose up -d --wait keycloak backup
```

The restored realm signs tokens with the same keys, so the sites that trust it keep working. A dump holds those keys and the providers' client secrets: keep every copy as you keep `.env`.

## Configure

| Variable | Meaning |
|---|---|
| `CARREL_AUTH_URL` | the public address, with `https://` |
| `CARREL_AUTH_ADMIN_URL` | where an operator opens the admin console; `http://127.0.0.1:8080` through an SSH tunnel by default |
| `CARREL_AUTH_BIND`, `CARREL_AUTH_PORT` | where Keycloak's port is published |
| `CARREL_AUTH_DB_PASSWORD` | PostgreSQL password |
| `CARREL_AUTH_ADMIN_CLIENT_ID`, `CARREL_AUTH_ADMIN_CLIENT_SECRET` | the service account `realm/apply.sh` signs in with, made at the first start |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | Google OAuth client; left empty, the provider is not set up |
| `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET` | GitHub OAuth app; left empty, the provider is not set up |
| `CARREL_AUTH_BACKUP_DIR`, `CARREL_AUTH_BACKUP_DAYS` | where the dumps go and how long they stay |

## Develop

```sh
cd theme
npm ci
npm run dev                  # the pages with made-up data, no Keycloak
npm run typecheck && npm run lint

docker build -t ghcr.io/zyx-tw/carrel-auth:ci .
bash deploy/smoke.sh         # the stack as deployed, with throwaway secrets
```

`?page=error.ftl&message=...` on the dev server draws another page.

## Limitations

- An account cannot link a second provider yet: one person who uses both gets the stop page on the second.
- `realm/apply.sh` adds and updates. A setting removed from the script stays in the realm until someone removes it there.
- The dumps stay on the same machine. Copy the backup directory elsewhere to survive the loss of the disk.
- The name of a GitHub account is its login at the first sign-in. When that person renames their GitHub account and someone else takes the old login, the newcomer is stopped until an admin renames the first account.
- An email from GitHub is recorded as not verified. Keycloak's GitHub provider takes the primary email without reading whether GitHub verified it. The first account to arrive with an email holds it: when someone else's GitHub account carried your email first, your own sign-in is stopped until an admin removes that account.
