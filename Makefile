# The shared targets of this umbrella (standards/one-way-in.md). Only the ones listed here exist so far.
.DEFAULT_GOAL := help
.PHONY: help sync mirror-images

help: ## List the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | sed -E 's/:.*## /\t/' | sort

sync: ## Bring every submodule, and theirs, to the latest main of its origin (OU-WI-11)
	@scripts/sync-submodules.sh

mirror-images: ## Copy each CI base image of scripts/ci-images.json to the organisation's mirror on ghcr.io, by digest
	@scripts/mirror-images.sh
