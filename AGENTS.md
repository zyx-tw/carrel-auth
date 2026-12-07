# AGENTS.md

Rules for anyone changing this repository, people and coding agents alike. The README says what it is and how to run it.

## The one rule of the realm

An account comes only from an identity provider. Nobody types a name, an email or a password. A change that adds a form a person fills in (sign-up, profile review, account linking by email, password reset) breaks this rule and needs a second reviewer.

## Where to work

- Edit anywhere. Build the image and run the smoke test on a Linux machine with Docker.
- Node 24 for `theme/`. The image build needs no local Java: Maven runs inside the `Dockerfile`.

## Checks

CI runs these on every pull request. Run them before you push:

```sh
cd theme && npm ci && npm run typecheck && npm run lint && npx prettier --check .
docker build -t ghcr.io/zyx-tw/carrel-auth:ci . && bash deploy/smoke.sh
```

A change to a page also needs screenshots at 1280 and 390 wide from `npm run dev`.

## Pull requests

1. One branch, one pull request. The title is a Conventional Commit.
2. The body has a Verification section: what you ran and what you saw.
3. Squash merge once every check passes.

## The theme

- `theme/src/login/pages/Login.tsx` draws the sign-in page. Every other Keycloak page keeps Keycloak's markup inside `Template.tsx` and `main.css`.
- The look is the zyx.tw one: soft white page, ink text, Maple Mono, the mark top left, Privacy and Terms bottom left, the year bottom right. English only.
- Copy uses no em dashes and no middle dots.
- The font files ship inside the theme. Do not load a font, a script or a style from another host on a page that signs people in.

## The realm

- `realm/apply.sh` is the only place realm settings live. Do not change the live realm by hand; change the script and deploy.
- The script runs inside the Keycloak image, which has bash and `kcadm.sh` and no curl, jq or python.
- Secrets come from the environment. Never print one and never commit `.env`.
- `deploy/smoke-sign-in.py` signs in through a stand-in provider and then tries every typed way in. A change to a flow, a required action or a client adds its case there.

## Deploy

- The stack runs on VM 117 (`ssh compose`) in `/opt/carrel-auth`. Its `.env` (mode 600) holds the secrets and the providers' credentials. Keycloak's port there is 3180.
- A merge to `main` ships through land (app `carrel-auth`): carrel-deployd on VM 117 runs `deploy/carrel-start.sh`, which sets `CARREL_AUTH_VERSION` to `sha-<commit>`, starts the stack, applies the realm and takes a dump. Wait for it with `golem-watch zyx-tw/carrel-auth <sha>`.
- The public name is `auth.carrel.zyx.tw`: a Cloudflare A record (DNS only) to the gateway, and this block in the gateway's Caddyfile. Only the five paths go through; the admin console, the master realm and the account console answer 404.

  ```
  auth.carrel.zyx.tw {
  	import access
  	@public path /realms/carrel/.well-known/* /realms/carrel/protocol/* /realms/carrel/login-actions/* /realms/carrel/broker/* /resources/*
  	handle @public {
  		reverse_proxy <VM 117>:3180
  	}
  	handle {
  		respond 404
  	}
  }
  ```

- The Proxmox firewall of VM 117 lets only the gateway reach port 3180.
- There is no admin person. Admin work goes through `kcadm.sh` with the service account in `.env`: `docker compose run --rm --entrypoint /bin/bash realm` in `/opt/carrel-auth`. A change that should last goes into `realm/apply.sh` instead.
- Dumps are in `/opt/carrel-auth/backups`. The off-machine copy is the daily Proxmox backup of VM 117.
- After a deploy, check the live site: the sign-in page shows both buttons, and `https://auth.carrel.zyx.tw/admin/` answers 404.
