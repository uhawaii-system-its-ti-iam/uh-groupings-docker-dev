# Makefile - UH Groupings Docker development workflow
#
# This keeps the existing compose files and scripts in place, while providing a
# single entry point for the common local-development workflow.

SHELL := /bin/sh
.DEFAULT_GOAL := help

ENV_FILE ?= .env
COMPOSE ?= docker-compose
UNAME_S := $(shell uname -s 2>/dev/null || echo unknown)

VAULT_DIR := vault
GROUPINGS_DIR := groupings

VAULT_PROJECT ?= vault
GROUPINGS_PROJECT ?= groupings

VAULT_COMPOSE_FILE := $(VAULT_DIR)/docker-compose.yml
GROUPINGS_REACT_COMPOSE_FILE := $(GROUPINGS_DIR)/docker-compose-react.yml
GROUPINGS_ANGULAR_COMPOSE_FILE := $(GROUPINGS_DIR)/docker-compose-angular.yml

VAULT_HEALTH_URL ?= http://127.0.0.1:8200/v1/sys/health
BOOT_READY_TIMEOUT ?= 300

-include $(ENV_FILE)

# The compose files expect USERPROFILE/USERNAME. In Bash-like shells, these
# should be Docker-friendly paths, not Windows backslash paths.
USERNAME ?= $(USER)
ifeq ($(strip $(USERNAME)),)
USERNAME := $(shell id -un 2>/dev/null || echo user)
endif

ifeq ($(origin USERPROFILE), environment)
ifneq ($(filter MINGW% MSYS% CYGWIN%,$(UNAME_S)),)
USERPROFILE := $(HOME)
endif
endif

ifeq ($(strip $(USERPROFILE)),)
ifneq ($(strip $(WSL_DISTRO_NAME)),)
USERPROFILE := /mnt/c/Users/$(USERNAME)
else
USERPROFILE := $(HOME)
endif
endif

VAULT_DATA_DIR ?= $(USERPROFILE)/.vault/uhgroupings/data
VAULT_CONFIG_DIR ?= $(USERPROFILE)/.vault/uhgroupings/config

export GROUPINGS_API_DIR
export GROUPINGS_UI_DIR
export GROUPINGS_REACT_UI_DIR
export GROUPINGS_ANGULAR_UI_DIR
export UI_TYPE
export USERPROFILE
export USERNAME
export VAULT_HEALTH_URL
export VAULT_DATA_DIR
export VAULT_CONFIG_DIR

VAULT_COMPOSE = $(COMPOSE) --env-file "$(ENV_FILE)" -p "$(VAULT_PROJECT)" -f "$(VAULT_COMPOSE_FILE)"

define RESOLVE_GROUPINGS_UI
ui_type="$${UI_TYPE:-}"; \
ui_dir="$${GROUPINGS_UI_DIR:-}"; \
case "$$ui_type" in \
	react|node) ui_dir="$${GROUPINGS_REACT_UI_DIR:-$${GROUPINGS_UI_DIR:-}}" ;; \
	angular|spring) ui_dir="$${GROUPINGS_ANGULAR_UI_DIR:-$${GROUPINGS_UI_DIR:-}}" ;; \
esac; \
if [ -z "$$ui_type" ]; then \
	if [ -n "$${GROUPINGS_UI_DIR:-}" ] && { [ -f "$${GROUPINGS_UI_DIR}/package.json" ] || [ -f "$${GROUPINGS_UI_DIR}/package-lock.json" ]; }; then \
		ui_type="react"; \
	elif [ -n "$${GROUPINGS_UI_DIR:-}" ] && [ -f "$${GROUPINGS_UI_DIR}/pom.xml" ]; then \
		ui_type="angular"; \
	elif [ -n "$${GROUPINGS_REACT_UI_DIR:-}" ] && [ -z "$${GROUPINGS_ANGULAR_UI_DIR:-}" ]; then \
		ui_type="react"; ui_dir="$$GROUPINGS_REACT_UI_DIR"; \
	elif [ -n "$${GROUPINGS_ANGULAR_UI_DIR:-}" ] && [ -z "$${GROUPINGS_REACT_UI_DIR:-}" ]; then \
		ui_type="angular"; ui_dir="$$GROUPINGS_ANGULAR_UI_DIR"; \
	fi; \
fi
endef

define GROUPINGS_COMPOSE
$(RESOLVE_GROUPINGS_UI); \
case "$$ui_type" in \
	react|node) compose_file="$(GROUPINGS_REACT_COMPOSE_FILE)" ;; \
	angular|spring) compose_file="$(GROUPINGS_ANGULAR_COMPOSE_FILE)" ;; \
	*) echo "Error: set UI_TYPE=react or UI_TYPE=angular in $(ENV_FILE), or run make react/make angular."; exit 1 ;; \
esac; \
test -n "$$ui_dir" || { echo "Error: no UI directory configured for $$ui_type. Set GROUPINGS_$$(printf '%s' "$$ui_type" | tr '[:lower:]' '[:upper:]')_UI_DIR or GROUPINGS_UI_DIR in $(ENV_FILE)."; exit 1; }; \
GROUPINGS_UI_DIR="$$ui_dir" $(COMPOSE) --env-file "$(ENV_FILE)" -p "$(GROUPINGS_PROJECT)" -f "$$compose_file"
endef

define WAIT_FOR_SERVICE_LOG
$(RESOLVE_GROUPINGS_UI); \
case "$$ui_type" in \
	react|node) compose_file="$(GROUPINGS_REACT_COMPOSE_FILE)" ;; \
	angular|spring) compose_file="$(GROUPINGS_ANGULAR_COMPOSE_FILE)" ;; \
	*) echo "Error: set UI_TYPE=react or UI_TYPE=angular in $(ENV_FILE), or run make react/make angular."; exit 1 ;; \
esac; \
service="$(1)"; \
label="$(2)"; \
pattern="$(3)"; \
timeout="$(BOOT_READY_TIMEOUT)"; \
echo "Waiting for $$label startup (timeout $${timeout}s)..."; \
start_time="$$(date +%s)"; \
end_time=$$(($$start_time + $$timeout)); \
next_notice=$$(($$start_time + 30)); \
while :; do \
	container_id="$$(GROUPINGS_UI_DIR="$$ui_dir" $(COMPOSE) --env-file "$(ENV_FILE)" -p "$(GROUPINGS_PROJECT)" -f "$$compose_file" ps -q "$$service" 2>/dev/null || true)"; \
	if [ -n "$$container_id" ] && [ "$$(docker inspect -f '{{.State.Running}}' "$$container_id" 2>/dev/null || echo false)" != "true" ]; then \
		status="$$(docker inspect -f '{{.State.Status}}' "$$container_id" 2>/dev/null || echo unknown)"; \
		exit_code="$$(docker inspect -f '{{.State.ExitCode}}' "$$container_id" 2>/dev/null || echo unknown)"; \
		echo "Error: $$label container stopped before it was ready (status $$status, exit $$exit_code)."; \
		GROUPINGS_UI_DIR="$$ui_dir" $(COMPOSE) --env-file "$(ENV_FILE)" -p "$(GROUPINGS_PROJECT)" -f "$$compose_file" logs --tail=40 "$$service"; \
		exit 1; \
	fi; \
	if GROUPINGS_UI_DIR="$$ui_dir" $(COMPOSE) --env-file "$(ENV_FILE)" -p "$(GROUPINGS_PROJECT)" -f "$$compose_file" logs --no-color "$$service" 2>/dev/null | grep -E "$$pattern" >/dev/null; then \
		echo "Success: $$label started."; \
		break; \
	fi; \
	now="$$(date +%s)"; \
	if [ "$$now" -ge "$$end_time" ]; then \
		echo "Error: timed out waiting for $$label to start."; \
		echo "Run 'make logs SERVICE=$$service' to inspect container logs."; \
		GROUPINGS_UI_DIR="$$ui_dir" $(COMPOSE) --env-file "$(ENV_FILE)" -p "$(GROUPINGS_PROJECT)" -f "$$compose_file" logs --tail=40 "$$service"; \
		exit 1; \
	fi; \
	if [ "$$now" -ge "$$next_notice" ]; then \
		elapsed=$$(($$now - $$start_time)); \
		remaining=$$(($$end_time - $$now)); \
		echo "Still waiting for $$label startup ($${elapsed}s elapsed, $${remaining}s before timeout)..."; \
		next_notice=$$(($$now + 30)); \
	fi; \
	sleep 2; \
done
endef

define WAIT_FOR_BOOT_LOG
$(call WAIT_FOR_SERVICE_LOG,$(1),$(2) Spring Boot application,Started .* in .* seconds)
endef

define WAIT_FOR_UI_READY
$(RESOLVE_GROUPINGS_UI); \
case "$$ui_type" in \
	react|node) ui_service="groupings-ui-react"; ui_label="React UI"; ui_pattern="Ready in .*s|started server on|Local:.*8080" ;; \
	angular|spring) ui_service="groupings-ui-angular"; ui_label="Angular UI Spring Boot application"; ui_pattern="Started .* in .* seconds" ;; \
	*) echo "Error: set UI_TYPE=react or UI_TYPE=angular in $(ENV_FILE), or run make react/make angular."; exit 1 ;; \
esac; \
$(call WAIT_FOR_SERVICE_LOG,$$ui_service,$$ui_label,$$ui_pattern)
endef

.PHONY: help init vault up down restart logs ps clean reset-vault \
	check-env check-groupings-env check-vault vault-status vault-logs groupings-logs \
	groupings-down build react angular

help: ## Show available commands.
	@awk 'BEGIN {FS = ":.*## "; printf "\nUH Groupings Docker dev targets:\n\n"} /^[a-zA-Z0-9_.-]+:.*## / {printf "  %-18s %s\n", $$1, $$2} END {printf "\nVariables: ENV_FILE=%s COMPOSE=%s UI_TYPE=%s\n\n", "$(ENV_FILE)", "$(COMPOSE)", "$(UI_TYPE)"}' $(MAKEFILE_LIST)

init: check-env vault ## Prepare local config, start Vault, then follow Vault README init/unseal/secret steps.
	@echo "Vault is started without deleting persisted data."
	@echo "Next: initialize/unseal Vault if needed, enable KV v2, store kv/uhgroupings, then run 'make up'."

vault: check-env ## Create Vault folders/config and start the Vault compose stack.
	@mkdir -pv "$${VAULT_DATA_DIR}" "$${VAULT_CONFIG_DIR}"
	@cp -v "$(VAULT_DIR)/vault-config.hcl" "$${VAULT_CONFIG_DIR}/vault-config.hcl"
	@$(VAULT_COMPOSE) up -d
	@echo "Success: the Vault container has started. See vault/README.md for init, unseal, and secret setup."

up: check-groupings-env check-vault ## Build/rebuild and start the Groupings API and UI stack.
	@$(GROUPINGS_COMPOSE) up --build -d
	@$(call WAIT_FOR_BOOT_LOG,groupings-api,Groupings API)
	@$(WAIT_FOR_UI_READY)

build: up ## Alias for up; mirrors the old build scripts.

react: UI_TYPE=react
react: check-groupings-env check-vault ## Build/rebuild and start Groupings using the React compose file.
	@$(GROUPINGS_COMPOSE) up --build -d
	@$(call WAIT_FOR_BOOT_LOG,groupings-api,Groupings API)
	@$(WAIT_FOR_UI_READY)

angular: UI_TYPE=angular
angular: check-groupings-env check-vault ## Build/rebuild and start Groupings using the Angular compose file.
	@$(GROUPINGS_COMPOSE) up --build -d
	@$(call WAIT_FOR_BOOT_LOG,groupings-api,Groupings API)
	@$(WAIT_FOR_UI_READY)

down: groupings-down ## Stop Groupings and Vault containers without deleting Vault data.
	@$(VAULT_COMPOSE) down --remove-orphans

groupings-down: check-groupings-env ## Stop Groupings containers without deleting named volumes.
	@$(GROUPINGS_COMPOSE) down --remove-orphans

restart: check-groupings-env check-vault ## Restart the Groupings stack without restarting Vault.
	@$(GROUPINGS_COMPOSE) restart

logs: groupings-logs ## Tail Groupings logs. Use SERVICE=name to limit output.

groupings-logs: check-groupings-env ## Tail Groupings logs. Use SERVICE=name to limit output.
	@$(GROUPINGS_COMPOSE) logs -f $(SERVICE)

vault-logs: ## Tail Vault logs.
	@$(VAULT_COMPOSE) logs -f vault

ps: check-groupings-env ## Show Vault and Groupings container status.
	@$(VAULT_COMPOSE) ps
	@$(GROUPINGS_COMPOSE) ps

vault-status: ## Check Vault health and explain the common development states.
	@$(MAKE) --no-print-directory check-vault

clean: check-groupings-env ## Stop stacks and remove Groupings named volumes/caches; preserve Vault file storage.
	@$(GROUPINGS_COMPOSE) down -v --remove-orphans
	@$(VAULT_COMPOSE) down --remove-orphans
	@echo "Clean complete. Vault data under your home directory was not removed."

reset-vault: ## Destructively wipe persisted Vault file storage after the existing reset prompt.
	@echo "Warning: This removes all Vault data under $${VAULT_DATA_DIR} (secrets, keys). You must re-init and unseal."
	@printf "Press Enter to continue, or Ctrl+C to cancel. "; read _
	@$(VAULT_COMPOSE) down --remove-orphans 2>/dev/null || true
	@if [ -d "$${VAULT_DATA_DIR}" ]; then \
		find "$${VAULT_DATA_DIR}" -mindepth 1 -maxdepth 1 -exec rm -rf {} +; \
		echo "Success: Vault data directory cleared."; \
	else \
		echo "Info: no data directory at $${VAULT_DATA_DIR}."; \
	fi
	@echo "Start Vault again with 'make vault'."

check-env:
	@test -f "$(ENV_FILE)" || { echo "Error: $(ENV_FILE) is required. Copy .env.sample to $(ENV_FILE) and fill it in."; exit 1; }

check-groupings-env: check-env
	@test -n "$${GROUPINGS_API_DIR:-}" || { echo "Error: GROUPINGS_API_DIR is required in $(ENV_FILE)."; exit 1; }
	@$(RESOLVE_GROUPINGS_UI); \
	test -n "$$ui_dir" || { echo "Error: no UI directory configured. Set GROUPINGS_REACT_UI_DIR, GROUPINGS_ANGULAR_UI_DIR, or GROUPINGS_UI_DIR in $(ENV_FILE)."; exit 1; }; \
	case "$$ui_type" in \
		react|node) [ -n "$${GROUPINGS_REACT_UI_DIR:-$${GROUPINGS_UI_DIR:-}}" ] || { echo "Error: GROUPINGS_REACT_UI_DIR is required for React in $(ENV_FILE)."; exit 1; } ;; \
		angular|spring) [ -n "$${GROUPINGS_ANGULAR_UI_DIR:-$${GROUPINGS_UI_DIR:-}}" ] || { echo "Error: GROUPINGS_ANGULAR_UI_DIR is required for Angular in $(ENV_FILE)."; exit 1; } ;; \
		*) echo "Error: set UI_TYPE=react or UI_TYPE=angular in $(ENV_FILE), or run make react/make angular."; exit 1 ;; \
	esac; \
	if [ ! -d "$$ui_dir" ]; then \
		echo "Warning: UI directory '$$ui_dir' was not found by this shell; Docker Compose may still resolve it if it is a native host path."; \
	fi
	@if [ -d "$${GROUPINGS_API_DIR}" ] && [ ! -f "$${GROUPINGS_API_DIR}/mvnw" ]; then \
		echo "Error: GROUPINGS_API_DIR must point at the API Maven wrapper directory."; \
		exit 1; \
	fi
	@if [ ! -d "$${GROUPINGS_API_DIR}" ]; then \
		echo "Warning: GROUPINGS_API_DIR was not found by this shell; Docker Compose may still resolve it if it is a native host path."; \
	fi

check-vault:
	@http_status="$$(curl -s -o /dev/null -w "%{http_code}" "$(VAULT_HEALTH_URL)" 2>/dev/null || true)"; \
	if [ -z "$$http_status" ]; then http_status="000"; fi; \
	case "$$http_status" in \
		200|429|472|473) echo "Success: Vault is running and ready enough for Groupings (HTTP $$http_status)." ;; \
		501) echo "Error: Vault is not initialized. Run Vault init/unseal steps from vault/README.md first."; exit 1 ;; \
		503) echo "Error: Vault is sealed. Unseal Vault before deploying Groupings."; exit 1 ;; \
		*) echo "Error: Vault is not available at $(VAULT_HEALTH_URL) (HTTP $$http_status). Run 'make vault' and review vault/README.md."; exit 1 ;; \
	esac
