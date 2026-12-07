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

## Approve a person

Signing in only makes an account. To let a person use a Carrel site that trusts this realm, an admin gives them a Carrel name and puts them in exactly one group: `carrel-members`, or `carrel-admins` for an admin. Run this in `/opt/carrel-auth` on VM 117. `deploy/smoke.sh` runs this same block:

```sh
docker compose run --rm -T --entrypoint /bin/bash realm -s <<'EOF'
set -euo pipefail
account=<account name>; name=<carrel name>; to=carrel-members   # or carrel-admins, or none
kc=/opt/keycloak/bin/kcadm.sh; export KCADM_CONFIG=/tmp/k
$kc config credentials --server http://keycloak:8080 --realm master --client "$KC_BOOTSTRAP_ADMIN_CLIENT_ID" --secret "$KC_BOOTSTRAP_ADMIN_CLIENT_SECRET" >/dev/null 2>&1
group() { $kc get groups -r carrel --fields id,name --format csv --noquotes | while IFS=, read -r i n; do if [ "$n" = "$1" ]; then echo "$i"; fi; done; }
id=$($kc get users -r carrel -q exact=true -q username="$account" --fields id --format csv --noquotes)
members=$(group carrel-members); admins=$(group carrel-admins); target=
[ "$to" = none ] || target=$(group "$to")
[ -n "$id" ] || { echo "no account $account" >&2; exit 1; }
[ -n "$members" ] && [ -n "$admins" ] && { [ "$to" = none ] || [ -n "$target" ]; } || { echo "no group $to" >&2; exit 1; }
# The name first: a name Keycloak refuses leaves the groups as they were.
[ -z "$target" ] || $kc update users/$id -r carrel -s "attributes.carrel_username=[\"$name\"]"
for g in $members $admins; do $kc delete users/$id/groups/$g -r carrel; done
[ -z "$target" ] || $kc update users/$id/groups/$target -r carrel -n
$kc get users/$id/groups -r carrel --fields path --format csv --noquotes   # the one group, or nothing
EOF
```

- To promote or demote, run it again with the other group: it removes both groups before adding one.
- To take access away, run it with `to=none`: it removes both groups and prints nothing. The person's next token has no group, and Carrel refuses it. A token already issued stays valid until it expires.
- The Carrel name becomes the person's name and SSH principal on Carrel. Check that no other account has it: Keycloak does not keep it unique.
- Group membership and names are data, not code: never write a person's account name or email into this repository, an issue or a pull request.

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
- Dumps are in `/opt/carrel-auth/backups`. The off-machine copy is the daily Proxmox backup of VM 117 (see "Get a dump back from the Proxmox backup").
- The DNS record, the gateway's Caddyfile and the firewall file of VM 117 are recorded in the private `zyx-tw/network` repository. Change them there first, then run its `tools/drift.sh`.
- After a deploy, check the live site: the sign-in page shows both buttons, and `https://auth.carrel.zyx.tw/admin/` answers 404.

## Get a dump back from the Proxmox backup

Use this when VM 117 or its disk is lost. Run it on the Proxmox host as root. It reads only.

```sh
store=<name of the Proxmox Backup Server storage>
cfg() { awk -v s="pbs: $store" -v k="$1" '$0==s{f=1;next} /^[a-z]+: /{f=0} f&&$1==k{print $2; exit}' /etc/pve/storage.cfg; }
export PBS_REPOSITORY="$(cfg username)@$(cfg server):$(cfg datastore)" PBS_FINGERPRINT="$(cfg fingerprint)"
export PBS_PASSWORD="$(cat "/etc/pve/priv/storage/$store.pw")"

pvesm list "$store" --vmid 117          # the snapshots; take the newest: vm/117/<time>
snap=vm/117/<time>
dir=/drive-scsi0.img.fidx/part/1/opt/carrel-auth/backups
proxmox-file-restore list "$snap" "$dir"

d=$(mktemp -d)
proxmox-file-restore extract "$snap" "$dir/keycloak-<time>.sql.gz" - > "$d/keycloak.sql.gz"
gzip -t "$d/keycloak.sql.gz"            # no output: the dump is whole

proxmox-file-restore status             # the helper VM that read the snapshot
proxmox-file-restore stop <name from status>
```

- Load the dump as the README's "Restore" section says, then delete `$d`. The dump holds the signing keys and the providers' client secrets.
- The path must start with `/drive-scsi0.img.fidx/part/<number>/`. A path without the partition number crashes the helper VM; stop it and try again.
- The tool takes the password from `PBS_PASSWORD`. With only `PBS_PASSWORD_FILE` it cannot start a helper VM.
- A snapshot holds the dumps that existed when the nightly backup ran. The newest dump can be up to 1 day older than the loss.
