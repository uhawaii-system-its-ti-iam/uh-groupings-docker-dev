# Table of Contents

<!-- TOC -->
* [Table of Contents](#table-of-contents)
* [Overview](#overview)
  * [Why KV instead of cubbyhole](#why-kv-instead-of-cubbyhole)
  * [Data persistence and reset](#data-persistence-and-reset)
  * [Network access and TLS (development only)](#network-access-and-tls-development-only)
  * [Expected Vault states](#expected-vault-states)
  * [Reminder to unseal the vault](#reminder-to-unseal-the-vault)
* [Installation](#installation)
  * [Vault Setup and Startup](#vault-setup-and-startup)
  * [Unseal an Existing Vault](#unseal-an-existing-vault)
  * [Enable the KV Secrets Engine](#enable-the-kv-secrets-engine)
  * [Store the Grouper API Password](#store-the-grouper-api-password)
    * [Manually](#manually)
    * [Application read policy and token](#application-read-policy-and-token)
    * [With the web UI](#with-the-web-ui)
  * [Migrating from cubbyhole](#migrating-from-cubbyhole)
* [Troubleshooting](#troubleshooting)
  * [version is obsolete](#version-is-obsolete)
  * [vault Error Head](#vault-error-head)
  * [connection refused](#connection-refused)
  * [API cannot read KV secret](#api-cannot-read-kv-secret)
  * [vault needs to be reinitialized](#vault-needs-to-be-reinitialized)
<!-- TOC -->

# Overview

Deploy a Docker container on a development localhost environment to run
HashiCorp Vault for a containerized UH Groupings development instance.

Vault persistently stores the Grouper API password used by the UH Groupings API.
When the Groupings API starts, it reads the password from Vault.

## Why KV instead of cubbyhole

The Groupings API password is stored in the **KV (Key-Value) secrets engine** at
`kv/uhgroupings`, not in cubbyhole.

Cubbyhole is scoped to a single Vault token: only the token that **wrote** a
cubbyhole secret can **read** it. That is awkward for application credentials
when the operator token (UI / CLI) and the application token (local overrides
file) differ, or after token rotation.

KV stores secrets at a shared path. Access is controlled by **policies**, so an
operator can write the secret with a root or admin token while the API uses a
separate read-only token in `uh-groupings-api-overrides.properties`.

## Data persistence and reset

Vault file storage lives under your home directory:

- macOS / Linux: `~/.vault/uhgroupings/data`
- Windows WSL example: `/mnt/c/Users/<username>/.vault/uhgroupings/data`

The Makefile uses `USERPROFILE` from `.env` or from shell auto-detection to find
this location. Make sure `.env` uses paths that match the shell where you run
`make`.

Running `make vault` from the repository root creates the data and config
folders if needed and **does not** delete existing storage. Secrets, tokens on
disk, and initialization therefore survive stopping and restarting the container.
You still need to **unseal** after each Vault restart.

To wipe Vault storage and start from a clean slate, run from the repository
root:

    make reset-vault
    make vault

`make reset-vault` is destructive. It prompts first, then removes persisted
Vault data under `${USERPROFILE}/.vault/uhgroupings/data`. After this, you must
run `vault operator init` again and keep the new unseal key and root token.

`docker-compose.yml` mounts this path into the container; do not rely on manual
`rm` unless you know what you are removing.

## Network access and TLS (development only)

Docker Compose maps Vault to **127.0.0.1:8200** on the host, so it is not exposed
on all interfaces. The UI and API remain reachable from your machine at
`http://localhost:8200` or `http://127.0.0.1:8200`.

`vault-config.hcl` disables TLS for local development only. This layout is
**not** suitable for production; production deployments should use proper TLS and
hardening.

## Expected Vault states

Before building Groupings containers, `make up` calls
`GET http://127.0.0.1:8200/v1/sys/health`. Typical outcomes:

| HTTP status | Meaning (dev) |
|-------------|----------------|
| 200, 429, 472, 473 | Vault is up in a state where deploy can proceed. |
| 503 | Sealed - unseal before deploying Groupings. |
| 501 | Not initialized - run `vault operator init` and unseal first. |
| 000 | Vault is not reachable - run `make vault` and confirm Docker is running. |

## Reminder to unseal the vault

Each time the Vault container is restarted, Vault usually needs to be unsealed.
The unseal key is required:

- http://localhost:8200/ui/vault/unseal

Stopping Groupings with `make groupings-down` leaves Vault running and usually
keeps it unsealed. Stopping everything with `make down` stops Vault too, so the
next `make vault` usually needs an unseal step.

# Installation

Prep the environment and start Vault from the repository root:

    cd uh-groupings-docker-dev
    cp .env.sample .env
    # Edit .env for your OS/shell paths.
    make vault

The legacy `build.sh`, `build.ps1`, `reset-vault.sh`, and `reset-vault.ps1`
scripts are still present as fallback references, but the Makefile is the
preferred workflow.

## Vault Setup and Startup

- For development only, 1 unseal key is required rather than the usual 2-3.
- Vault needs to be unsealed upon initialization, after a service restart, or if
  it has been manually sealed.
- Vault must be unsealed before `make up` can deploy Groupings.
- The root token is used to configure Vault, enable secret engines, write
  secrets, and create policies. The Groupings API should use a dedicated
  read-only token when possible.

After `make vault` starts the container, initialize Vault:

    docker exec -it groupings-vault sh
    vault operator init -key-shares=1 -key-threshold=1

Save the printed `Unseal Key 1` and `Initial Root Token`.

Then unseal and log in:

    vault operator unseal <Unseal_Key>
    vault login <Root_Token>

## Unseal an Existing Vault

If Vault has already been initialized but was restarted, start the container and
unseal it before running `make up`:

    cd uh-groupings-docker-dev
    make vault
    docker exec -it groupings-vault sh
    vault operator unseal <Unseal_Key>
    vault status
    exit

`vault status` should show `Sealed false`. Unsealing does not recreate Vault
data, secrets, or tokens; it only unlocks the already-initialized Vault so the
Groupings API can read secrets.

## Enable the KV Secrets Engine

Run once per Vault instance after init and unseal:

    vault login
    vault secrets enable -path=kv -version=2 kv

`-version=2` is explicit so the mount is unambiguously KV v2 regardless of the
Vault image's default. The policy and HTTP path below (`kv/data/uhgroupings`,
`/v1/kv/data/uhgroupings`) depend on KV v2's `data/` segment.

If the engine is already enabled at a different version, disable it first
(`vault secrets disable kv`) and re-enable with `-version=2`, then re-write the
secret. If it is already enabled as v2, Vault reports that the path is in use;
that is fine.

## Store the Grouper API Password

Important Vault values referenced throughout this README and by the Groupings
API at runtime:

- Vault path: `kv/uhgroupings` (Spring: `vault://kv/uhgroupings`)
- Password key: `grouperClient.webService.password`
- Vault UI: http://localhost:8200
- Vault URL: http://localhost:8200/v1/kv/data/uhgroupings

### Manually

Replace `sample_password` with the actual Grouper test API password:

    vault login
    vault kv put kv/uhgroupings grouperClient.webService.password=sample_password
    vault kv get kv/uhgroupings

### Application read policy and token

The Groupings API reads the secret using `spring.cloud.vault.token` from the
local overrides file, which is not committed to git:

    ~/.<username>-conf/uh-groupings-api-overrides.properties

Apply the read policy from this repository if you are using the Vault CLI from
the host:

    cd uh-groupings-docker-dev/vault
    vault policy write groupings-api-read policies/groupings-api-read.hcl
    vault token create -policy=groupings-api-read -format=json

If you are inside the Vault container and the repo is not mounted there, write
the policy to a temporary file:

    cat > /tmp/groupings-api-read.hcl <<'EOF'
    path "kv/data/uhgroupings" {
      capabilities = ["read"]
    }
    EOF
    vault policy write groupings-api-read /tmp/groupings-api-read.hcl
    vault token create -policy=groupings-api-read -format=json

Copy the generated `client_token` into the overrides file:

    spring.cloud.vault.token=<client_token>

For local development only, using the root token in overrides also works if it
can read KV. A dedicated read token is recommended so the API does not need the
same token that wrote the secret.

After **re-init** or using `make reset-vault`: obtain a new root token, re-enable
KV, run `vault kv put` again, update overrides with a new token, and restart the
Groupings API container.

### With the web UI

- Navigate to http://localhost:8200/ui/vault/dashboard
- Log in with the root token
- Open **kv** -> **uhgroupings** and create or edit the secret
- Use key `grouperClient.webService.password` and the Grouper API password as
  the value

## Migrating from cubbyhole

If you previously stored the password under `cubbyhole/uhgroupings`:

1. Unseal Vault and enable KV.
2. While still on the old setup, read the old value if needed:
   `vault read cubbyhole/uhgroupings`
3. Write to KV:
   `vault kv put kv/uhgroupings grouperClient.webService.password=<password>`
4. Create a read token or keep root in overrides.
5. Restart the Groupings stack so compose uses `vault://kv/uhgroupings`.

# Troubleshooting

## version is obsolete

    WARN[0000] .../docker-compose.yml: `version` is obsolete

Docker Compose v2 warns that the version setting is obsolete. Remove it from the
docker-compose file.

## vault Error Head

    vault Error Head "https://registry-1.docker.io/v2/library/vault/manifests/latest": unauth...

You must have a Docker Hub access token in order to download Docker images from
Docker Hub.

## connection refused

    operator init -key-shares=1 -key-threshold=1
    Get "http://127.0.0.1:8200/v1/sys/seal-status": dial tcp 127.0.0.1:8200: connect: connection refused

Start Vault first:

    make vault

## API cannot read KV secret

- Confirm Vault is unsealed and the secret exists: `vault kv get kv/uhgroupings`
- Confirm overrides contains a valid `spring.cloud.vault.token` with read access
  to `kv/data/uhgroupings` (or use root for local dev)
- If the API still fails, add to overrides or compose environment:
  - `spring.cloud.vault.kv.enabled=true`
  - `spring.cloud.vault.kv.backend=kv`

## vault needs to be reinitialized

This requires starting over:

1. From `uh-groupings-docker-dev/`, run `make reset-vault` to stop the stack and
   clear persisted data after confirming the prompt.
2. Start Vault again with `make vault`.
3. Initialize and unseal as in [Vault Setup and Startup](#vault-setup-and-startup).
4. Enable KV v2, write `kv/uhgroupings`, create policy/token, and update
   overrides as in [Store the Grouper API Password](#store-the-grouper-api-password).
