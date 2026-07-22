# UH Groupings Containers

Deploy development containers for the UH Groupings project. Container deployment
is designed to enable hot reloading. The Grouper API password is obtained from
the Vault container, which must be running and unsealed first.

Hot reloading tools such as Spring Boot DevTools detect changes to files in the
mounted source directories and can automatically reload the application or the
relevant parts of it. This eliminates the need to manually rebuild the image for
many source-code changes.

## Prerequisites

1. The Groupings API and UI projects must already be cloned on the local
   machine.
2. `.env` must exist at the root of this Docker development repo and contain
   paths for `GROUPINGS_API_DIR`, `GROUPINGS_REACT_UI_DIR`,
   `GROUPINGS_ANGULAR_UI_DIR`, and `UI_TYPE`.
3. The local overrides folder must exist at `${USERPROFILE}/.${USERNAME}-conf`.
4. The localhost Vault container must be running, initialized, unsealed, and
   contain the Groupings API password at `kv/uhgroupings`. See
   `vault/README.md` for details.

## Installation

Run the Groupings stack from the repository root:

    cd uh-groupings-docker-dev
    make vault-status
    make up

`make up` checks Vault health before starting Groupings. If Vault is sealed,
unseal it first:

    make vault
    docker exec -it groupings-vault sh
    vault operator unseal <Unseal_Key>
    exit
    make up

The legacy `build.sh` and `build.ps1` scripts are still present as fallback
references, but the Makefile is the preferred workflow.

## Common Commands

    make up               Build/start Groupings API and UI
    make react            Build/start Groupings with the React UI path
    make angular          Build/start Groupings with the Angular UI path
    make restart          Restart Groupings without rebuilding images
    make logs             Tail Groupings logs
    make groupings-down   Stop Groupings only; leave Vault running
    make down             Stop Groupings and Vault

Use `make restart` when you change local overrides, update the Vault token, or
change a Vault secret and need the Groupings API to reread configuration. Vault
itself does not need to restart when a Vault secret changes.

Use `make groupings-down` during normal development pauses if you want Vault to
remain running and unsealed. Use `make down` when you want to stop everything;
after `make down`, Vault usually needs to be unsealed again the next time it is
started.

## Spring Boot Profiles

localhost vs dockerhost

The containerized UI project requires the `dockerhost` profile in order to
connect to the containerized API. The containerized API project works fine with
the `localhost` profile.

## Browser Access to the Containerized Grouping UI

Use Docker Desktop or `make ps` to check that the Groupings containers are
running. Open the UI for the stack you started:

    # Angular default
    http://localhost:8080/uhgroupings/

    # React default
    http://localhost:8080/uhgroupings/

The compose files map both Angular and React to host port `8080`. Stop one UI
stack before starting the other.
