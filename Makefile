# rpi-edge-cluster: single entry point. Run `make help` for targets.

.DEFAULT_GOAL := help
.PHONY: help hooks changelog changelog-check git-host-settings lint cloud-init

help: ## Show this help
	@awk 'BEGIN {FS = ":.*##"; printf "Usage: make <target>\n\n"} \
	  /^[a-zA-Z_-]+:.*##/ { printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

## ---- Git workflow ---------------------------------------------------------
hooks: ## Install pre-commit + commit-msg (Conventional Commits) git hooks
	@pre-commit install

changelog: ## Regenerate CHANGELOG.md from main + this branch's PR title (TITLE="type(scope): ..." to override)
	@scripts/changelog.sh "$(TITLE)"

changelog-check: ## Fail if CHANGELOG.md is out of date (what the PR check runs)
	@CHECK=1 scripts/changelog.sh "$(TITLE)"

git-host-settings: ## Show the git host's merge settings + main protection (APPLY=1 to apply)
	@APPLY=$(APPLY) scripts/git-host-settings.sh

## ---- Quality --------------------------------------------------------------
lint: ## Run every pre-commit hook against all files
	@pre-commit run --all-files

## ---- Build ----------------------------------------------------------------
cloud-init: ## Render first-boot files into build/cloud-init/<node>/ (NODE=edge-w2 for one; needs the age key)
	@NODE=$(NODE) ansible-playbook -i localhost, -c local cloud-init/render.yml
