<div align="center">

<h1>carrel-auth</h1>

<p><strong>The Carrel main site, carrel.zyx.tw, as a Compose stack.</strong></p>

[![CI](https://img.shields.io/github/actions/workflow/status/zyx-tw/carrel-auth/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/zyx-tw/carrel-auth/actions)
[![License](https://img.shields.io/github/license/zyx-tw/carrel-auth?style=flat-square)](LICENSE)

</div>

`https://carrel.zyx.tw` is the [Carrel](https://github.com/zyx-tw/carrel) main site: a control plane with no machines, where lab sites report in. It signs its operators in with its own Carrel accounts.

## Features

- **A pinned release**: `site/Dockerfile` downloads one Carrel release and checks its SHA-256.
- **No machines**: `site/config.json` sets `no_machines` and `no_gateway`.
- **Own accounts**: the site is its own authorization server at `https://carrel.zyx.tw/accounts`, with one admin account, `root`.

## Quick start

```sh
cp .env.example .env
docker compose up -d carrel
```

The site listens on `CARREL_SITE_BIND:CARREL_SITE_PORT`. Put a reverse proxy with TLS in front that serves `carrel.zyx.tw` and keeps `/internal/*` closed.

## Configure

| Variable | Meaning |
|---|---|
| `CARREL_AUTH_VERSION` | the image tag of `ghcr.io/zyx-tw/carrel-site` |
| `CARREL_SITE_BIND`, `CARREL_SITE_PORT` | where the site's port is published |

To move to another Carrel release, change `CARREL_VERSION` and `CARREL_SHA256` in `site/Dockerfile`.

## Develop

```sh
docker build -f site/Dockerfile -t ghcr.io/zyx-tw/carrel-site:ci .
bash deploy/smoke-site.sh    # the site as deployed, on a fresh volume
```

## History

Until 2026-12-10 this stack also ran a Keycloak at `auth.carrel.zyx.tw` (realm `carrel`, sign-in with Google or GitHub) that the main site and lab sites trusted. Every site now signs in elsewhere, so it was retired. Its code is in the history before the commit that removed it, and its final backup is kept outside this repository.
