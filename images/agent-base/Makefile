# agent-base: the shared base image under every agent image in this repo.
#
#   make build   # build BASE_IMAGE, and tag it as AGENT_BASE for the agents
#   make check   # assert the toolchains work, as a guest would see them
#   make push    # push BASE_IMAGE to the registry (crane)
#   make all     # build + check + push
#
# You rarely run this directly. agent.mk runs `build` before every agent
# build, so an agent image is always built on the base from the same commit.
#
# The variables here are prefixed BASE_ because agent.mk calls this file as a
# sub-make. Its command-line variables (IMAGE, STOCK_IMAGE, ...) reach this
# file too, and a generic name would pick up the agent's value.

REGISTRY    ?= ghcr.io/brig-sh
PLATFORM    ?= linux/arm64
TAG         ?= $(if $(filter linux/amd64,$(PLATFORM)),amd64,arm64)
BASE_IMAGE  ?= $(REGISTRY)/agent-base:$(TAG)

# The name every images/<agent>/Dockerfile starts FROM, as the default of its
# AGENT_BASE build argument. bunny ignores --build-arg, so the bootable build
# always uses that default. The local build is tagged with the same name, and
# BuildKit's default docker builder resolves a local image before pulling.
#
# It is fixed to brig-sh even when REGISTRY points elsewhere, because it has
# to match the Dockerfiles. agent.mk's `check` asserts that the agent image
# sits on the layers of this tag, so a bootable build that pulled the
# published base instead fails there.
AGENT_BASE  ?= ghcr.io/brig-sh/agent-base:latest

SOURCE_URL  ?= https://github.com/brig-sh/community-images
REVISION    ?= $(shell git rev-parse HEAD 2>/dev/null || echo unknown)

.PHONY: all build check push

all: build check push

# Both tags are re-pointed on every build. Building the other arch locally
# moves AGENT_BASE, and the next agent build moves it back.
build:
	DOCKER_BUILDKIT=1 docker build --platform $(PLATFORM) \
		--provenance=false --sbom=false \
		--label org.opencontainers.image.source="$(SOURCE_URL)" \
		--label org.opencontainers.image.revision="$(REVISION)" \
		--label org.opencontainers.image.licenses="Apache-2.0" \
		--label org.opencontainers.image.title="brig agent base" \
		--label org.opencontainers.image.description="Shared toolchain base for the brig agent images" \
		-t $(BASE_IMAGE) -t $(AGENT_BASE) -f Dockerfile .

# Runs as root, since the base has no other account. agent.mk runs the same
# script again as each agent's own user.
check:
	@echo "==> checking $(BASE_IMAGE)"
	@docker run --rm -i --network none --platform $(PLATFORM) \
		--entrypoint /bin/sh $(BASE_IMAGE) -s < check-toolchain.sh
	@docker run --rm --platform $(PLATFORM) --entrypoint /bin/sh $(BASE_IMAGE) -c '\
		set -e; \
		test -x /usr/local/sbin/add-agent-user || { echo "missing add-agent-user"; exit 1; }; \
		for p in /.boot/kernel /urunc.json /urunit /urunit-agent; do \
			if [ -e "$$p" ]; then echo "agent-base carries $$p"; exit 1; fi; \
		done; \
		echo "ok: add-agent-user, no guest machinery"'

push:
	mkdir -p dist
	docker save $(BASE_IMAGE) -o dist/image.tar
	crane push dist/image.tar $(BASE_IMAGE)
	rm -f dist/image.tar
