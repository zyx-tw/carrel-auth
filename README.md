<div align="center">

<h1>carrel-auth</h1>

<p><strong>The Carrel main site, carrel.zyx.tw, as a Compose stack.</strong></p>

[![CI](https://img.shields.io/github/actions/workflow/status/zyx-tw/carrel-auth/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/zyx-tw/carrel-auth/actions)
[![License](https://img.shields.io/github/license/zyx-tw/carrel-auth?style=flat-square)](LICENSE)

**English** | [繁體中文](README.zh-TW.md) | [简体中文](README.zh-CN.md)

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

## Configuration

| Key | Sets |
|-----|------|
| `CARREL_AUTH_VERSION` | the image tag of `ghcr.io/zyx-tw/carrel-site` |
| `CARREL_SITE_BIND`, `CARREL_SITE_PORT` | where the site's port is published |

To move to another Carrel release, change `CARREL_VERSION` and `CARREL_SHA256` in `site/Dockerfile`.

## History

Until 2026-12-10 this stack also ran a Keycloak at `auth.carrel.zyx.tw` (realm `carrel`, sign-in with Google or GitHub) that the main site and lab sites trusted. Every site now signs in elsewhere, so it was retired. Its code is in the history before the commit that removed it, and its final backup is kept outside this repository.

## For AI agents

Facts for coding agents and LLM tools. The rules for changing the code are in [AGENTS.md](AGENTS.md).

- **Summary**: Compose stack that runs one pinned Carrel release as the main site `carrel.zyx.tw`, with no machines and its own accounts.
- **Type**: service
- **Interfaces**: HTTP `https://carrel.zyx.tw`, accounts at `/accounts`
- **Install**: `cp .env.example .env`
- **Run**: `docker compose up -d carrel`
- **Verify**: `bash deploy/smoke-site.sh` after `docker build -f site/Dockerfile -t ghcr.io/zyx-tw/carrel-site:ci .`
- **Config**: `CARREL_AUTH_VERSION`, `CARREL_SITE_BIND`, `CARREL_SITE_PORT`, and `CARREL_VERSION` with `CARREL_SHA256` in `site/Dockerfile`
- **Secrets**: the `root` password is in kilo-secrets as `kilo/carrel-main-root`; the site DB, which holds only its hash, is in the Compose volume on the host. Never in the repo. Set or rotate the password as [AGENTS.md](AGENTS.md#the-main-sites-sign-in) says, and update kilo-secrets with it.
- **Limits**: no machines and no gateway. Keep `/internal/*` closed at the reverse proxy.

## Development

```sh
git clone https://github.com/zyx-tw/carrel-auth && cd carrel-auth
docker build -f site/Dockerfile -t ghcr.io/zyx-tw/carrel-site:ci .
bash deploy/smoke-site.sh    # the site as deployed, on a fresh volume
```

CI runs `sh -n` on the shell scripts, builds the image and runs the smoke test. A merge to main deploys through land.

## License

[MIT](LICENSE)
