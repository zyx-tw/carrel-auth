# AGENTS.md

Rules for anyone changing this repository, people and coding agents alike. The README says what it is and how to run it.

## Where to work

- Edit anywhere. Build the image and run the smoke test on a Linux machine with Docker.

## Checks

CI runs these on every pull request. Run them before you push:

```sh
sh -n deploy/carrel-start.sh && bash -n deploy/smoke-site.sh
docker build -f site/Dockerfile -t ghcr.io/zyx-tw/carrel-site:ci . && bash deploy/smoke-site.sh
```

## Pull requests

1. One branch, one pull request. The title is a Conventional Commit.
2. The body has a Verification section: what you ran and what you saw.
3. Squash merge once every check passes.

## The main site's sign-in

The main site (`carrel.zyx.tw`) signs its operators in with Carrel accounts (zyx-tw/carrel#1680). Its only account is `root`, an admin. It has no sign-in until root has a password. In `/opt/carrel-auth` on VM 117, the command reads the password on stdin:

```sh
IFS= read -rs pw && printf '%s\n' "$pw" | docker compose exec -T carrel /usr/local/bin/carrel -config /etc/carrel/config.json -root-password; unset pw
```

It prints the account with `"username":"root"` and `"admin":true`. A new password ends every session and agent token of root. The password lives in kilo-secrets as `kilo/carrel-main-root`. An agent signs in at `https://carrel.zyx.tw/mcp`: the authorization server is `https://carrel.zyx.tw/accounts`.

## Deploy

- The stack runs on VM 117 (`ssh compose`) in `/opt/carrel-auth`. Its `.env` (mode 600) sets the image tag and the site's port, 3200.
- A merge to `main` ships through land (app `carrel-auth`): carrel-deployd on VM 117 runs `deploy/carrel-start.sh`, which sets `CARREL_AUTH_VERSION` to `sha-<commit>` and starts the site. carrel-deployd checks health on port 3200. Wait for it with `golem-watch zyx-tw/carrel-auth <sha>`.
- The gateway's Caddyfile serves `carrel.zyx.tw` from VM 117 port 3200. The DNS record, the Caddyfile and the firewall file of VM 117 are recorded in the private `zyx-tw/network` repository. Change them there first, then run its `tools/drift.sh`.
- After a deploy, check the live site: `https://carrel.zyx.tw/.well-known/oauth-protected-resource/mcp` names `https://carrel.zyx.tw/accounts`.
