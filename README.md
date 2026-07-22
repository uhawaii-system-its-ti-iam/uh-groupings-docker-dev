# Table of Contents
<!-- TOC -->
* [Table of Contents](#table-of-contents)
* [Overview](#overview)
  * [Work Remaining](#work-remaining)
  * [Anticipated localhost Tool(s)](#anticipated-localhost-tools)
  * [Questions and Answers](#questions-and-answers)
* [Setting Up](#setting-up)
  * [Spring Boot Hot Updates with DevTools](#spring-boot-hot-updates-with-devtools)
    * [DevTools Key Features](#devtools-key-features)
    * [Enable DevTools](#enable-devtools)
  * [Linux/macOS/Windows](#linuxmacoswindows)
  * [Configure `.env`](#configure-env)
  * [Common Make commands](#common-make-commands)
  * [Set up the vault](#set-up-the-vault)
  * [Set up the Groupings API and UI](#set-up-the-groupings-api-and-ui)
* [TODOs](#todos)
  * [Describe how best to handle password changes.](#describe-how-best-to-handle-password-changes)
<!-- TOC -->

# Overview

Use docker to develop the UH Groupings project on a locahost environment.

The docker stack contains the following:

1) Hashicorp vault container to secure the Grouper API password.
2) Groupings API container featuring hot updates.
3) Groupings UI container featuring hot updates.

## Work Remaining
For this project the following work remains to be done:
1) Determine what should be moved from the overrides file to the Vault, and test.
2) Determine how best to update the pom file for hot updates, and test.

## Anticipated localhost Tool(s)

- Docker Desktop (and a Docker Hub account)

## Questions and Answers

Is the overrides file still relevant? 
- Yes. It overrides properties without the danger of the changes ending up in a PR.

# Setting Up

## Spring Boot Hot Updates with DevTools

Hot Updates to the source code can be sync'ed to the running container and 
force the app in the container to be restarted. Spring Boot must be configured
appropriately to enable hot updates.

This is possible because the containers mount your source directories on your
localhost. The purpose of the containers is simply to run the projects.

### DevTools Key Features

- Automatic Restart: DevTools monitors for any changes in your classpath and 
automatically restarts your Spring Boot application.
- Live Reload: This feature allows you to refresh your browser automatically 
whenever there are changes detected to resources.
- Remote Development: It can also be configured to work with applications 
running in containers.

### Enable DevTools

_(enabling DevTools is optional)_

Add to Maven pom.xml:

    <dependencies>
        <dependency>
            <groupId>org.springframework.boot</groupId>
            <artifactId>spring-boot-devtools</artifactId>
            <scope>runtime</scope>
            <optional>true</optional>
        </dependency>
    </dependencies>

Add to dockerhost properties file:

    # Enable automatic restart
    spring.devtools.restart.enabled=true
    # Disable template caches
    spring.thymeleaf.cache=false

It may be necessary to add the following to the dockerhost properties file in
order to ensure that hot reloading to the container works as expected.

    spring.devtools.restart.polling-interval=1000
    spring.devtools.restart.trigger-file=/.trigger

## Linux/macOS/Windows

1. Install Docker Desktop (optional)

2. Download the project


    mkdir gitclone
    cd gitclone
    git clone https://github.com/uhawaii-system-its-ti-iam/uh-groupings-docker-dev.git
    cd uh-groupings-docker-dev

## Configure `.env`

Copy the sample environment file and fill in values for your local machine:

    cp .env.sample .env

Use paths that match the shell where you run `make`:

- macOS: `/Users/yourname/...`
- Windows WSL: `/mnt/c/Users/yourname/...`
- Windows Git Bash: `/c/Users/yourname/...`

The important values are:

    USERPROFILE=/path/to/your/home
    USERNAME=yourname
    GROUPINGS_API_DIR=/path/to/uh-groupings-api
    GROUPINGS_REACT_UI_DIR=/path/to/uh-groupings
    GROUPINGS_ANGULAR_UI_DIR=/path/to/uh-groupings-ui
    UI_TYPE=angular

`USERPROFILE` and `USERNAME` are used by Docker Compose to mount Vault data and
local override files. They are not secrets.

## Common Make commands

Run Make commands from the repository root:

    make help             Show available commands
    make vault            Start Vault without deleting data
    make vault-status     Check Vault health
    make up               Build/start Groupings API and UI
    make react            Build/start Groupings with the React UI path
    make angular          Build/start Groupings with the Angular UI path
    make groupings-down   Stop Groupings only; leave Vault running
    make down             Stop Groupings and Vault
    make restart          Restart Groupings only
    make logs             Tail Groupings logs
    make vault-logs       Tail Vault logs
    make reset-vault      Destructively wipe Vault data after a prompt

`make down` stops Vault, so Vault usually needs to be unsealed the next time it
is started. Use `make groupings-down` during normal development if you want to
stop the application containers but leave Vault running and unsealed.

## Set up the vault

The vault must be set up and the Grouper API password added to it before the
Groupings containers are created.

From the repository root:

    make vault

If this is a new Vault instance, initialize and unseal it:

    docker exec -it groupings-vault sh
    vault operator init -key-shares=1 -key-threshold=1
    vault operator unseal <UNSEAL_KEY>
    vault login <ROOT_TOKEN>
    vault secrets enable -path=kv -version=2 kv
    vault kv put kv/uhgroupings grouperClient.webService.password='<password>'

Create the application read policy and token:

    cat > /tmp/groupings-api-read.hcl <<'EOF'
    path "kv/data/uhgroupings" {
      capabilities = ["read"]
    }
    EOF
    vault policy write groupings-api-read /tmp/groupings-api-read.hcl
    vault token create -policy=groupings-api-read -format=json
    exit

Copy the generated `client_token` into your local overrides file:

    spring.cloud.vault.token=<client_token>

If Vault was already initialized but was restarted, unseal it before deploying
Groupings:

    make vault
    docker exec -it groupings-vault sh
    vault operator unseal <UNSEAL_KEY>
    exit
    make vault-status

Review `vault/README.md` for more detail. It covers KV secret setup at
`kv/uhgroupings`, how Vault data **persists** under your home directory across
container restarts, how to **reset** storage with `make reset-vault` when you
need a full re-init, localhost binding, and how **readiness**
(`/v1/sys/health`) and Vault states interact with `make up`.

## Set up the Groupings API and UI

After Vault is running, unsealed, and configured:

    make up

Open the UI at:

    # Angular default
    http://localhost:8080/uhgroupings/

    # React default
    http://localhost:8080/uhgroupings/

Review `groupings/README.md` for Groupings-specific notes and common commands.

# TODOs

## Describe how best to handle password changes.
