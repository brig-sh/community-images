# Shared build rules for every agent image. Each images/<agent>/Makefile sets
# AGENT (and whatever it wants to override) and includes this file.
#
#   make build   # agent-base + bunny image + guest binaries -> local IMAGE tag
#   make check   # assert the built image is bootable and has the CLI
#   make push    # push IMAGE to the registry (crane)
#   make all     # build + check + push
#
# The guest binaries (urunit, urunit-agent) are compiled from source rather
# than vendored, so an image always ships the current agent-capable init.
# Both sources are public, so nothing here needs credentials:
#
#   URUNC_SRC   a urunc checkout at the commit URUNC_REF pins, which is where
#               cmd/urunit-agent lives (the brig branch of
#               NOFireAI/urunc_fork). That commit is shared with hull and
#               boot-assets -- see the note on URUNC_REF.
#   URUNIT_SRC  a urunit checkout at the commit URUNIT_REF pins, which carries
#               the controlling-tty and reaping fixes. That commit is shared
#               with boot-assets -- see the note on URUNIT_REF.
#
# Leave them unset and `make build` clones both into dist/src itself.
#
# Everything compiles natively inside containers of the target platform, so
# no host cross-toolchain is needed -- this runs anywhere Docker does,
# including an Apple Silicon Mac.
#
# The default is arm64, which is what hull boots on macOS. For urunc on Linux:
#
#   make build PLATFORM=linux/amd64

REGISTRY    ?= ghcr.io/brig-sh
PLATFORM    ?= linux/arm64
# The tag follows the platform, so `make build PLATFORM=linux/amd64` produces
# the amd64 image without having to restate the tag as well.
TAG         ?= $(if $(filter linux/amd64,$(PLATFORM)),amd64,arm64)
IMAGE       ?= $(REGISTRY)/$(AGENT):$(TAG)
# The intermediate bunny image the overlay builds on. Per-arch, so building
# both locally does not have one clobber the other.
BUNNY_TAG   ?= brig-$(AGENT):bunny-$(TAG)

# The shared base under every agent image: ../agent-base, the toolchains and
# the add-agent-user helper. Each Dockerfile starts `FROM ${AGENT_BASE}` with
# this as the default. `build` and `stock` rebuild it locally first, so an
# agent image always sits on the base from the same commit. See
# ../agent-base/Makefile for why the name is fixed to brig-sh.
AGENT_BASE  ?= ghcr.io/brig-sh/agent-base:latest

# The stock variant: the same rootfs as an ordinary container image, with none
# of the microVM machinery. No guest kernel, no urunit, no urunc.json -- just
# the agent CLI on Ubuntu, for docker/podman/Kubernetes, or as a base to build
# your own guest image on.
#
# Built from the *same* Dockerfile with the bunny `#syntax` line stripped,
# never from a copy. Two Dockerfiles per agent would drift, and the whole
# claim here is that the two variants contain the same thing.
STOCK_IMAGE ?= $(REGISTRY)/$(AGENT)-stock:$(TAG)

# uid 501 is the first human user on macOS. Files the agent writes to a
# virtiofs share (its persistent home, a mounted project) then land with the
# host user's ownership and stay writable both ways.
#
# It is not only a convention the guest keeps to itself. hull reads the image's
# configured user, resolves it against the image's own /etc/passwd, and passes
# the pair to the VMM as --fs-uid/--fs-gid, which is what the share is
# presented as inside the guest. An image with no user set gets neither flag
# and its share arrives owned by root, where a non-root agent cannot create
# anything at the top of its own home -- and cannot fix it either, because
# chown on a virtiofs mount root returns EINVAL.
AGENT_UID   ?= 501

# What an unset account means is the image's business, not this file's: an
# image that names one here overrides its Dockerfile's default, and one that
# leaves these alone keeps it.
AGENT_USER  ?=
AGENT_HOME  ?=

# Passed only when set. `--build-arg AGENT_USER=` is not "leave the default
# alone", it is "the account is the empty string", and docker takes it
# literally: the image ends on USER with nothing after it.
account_args = $(if $(AGENT_USER),--build-arg AGENT_USER=$(AGENT_USER)) \
               $(if $(AGENT_HOME),--build-arg AGENT_HOME=$(AGENT_HOME))

# The agent CLI release to install, for an image that takes one. The image
# names its Dockerfile ARG in CLI_VERSION_ARG; CI sets CLI_VERSION from the
# dispatch input. Passed only when both are set, for the reason above: an
# empty value would replace the Dockerfile's default with the empty string.
CLI_VERSION     ?=
CLI_VERSION_ARG ?=
version_args = $(if $(and $(CLI_VERSION),$(CLI_VERSION_ARG)),--build-arg $(CLI_VERSION_ARG)=$(CLI_VERSION))

SOURCE_URL  ?= https://github.com/brig-sh/community-images
REVISION    ?= $(shell git rev-parse HEAD 2>/dev/null || echo unknown)

URUNC_SRC   ?=
URUNIT_SRC  ?=
URUNC_REPO  ?= https://github.com/NOFireAI/urunc_fork

# URUNC_REF is a commit, and it is the same commit two other repositories pin:
#
#   hull/go.mod       replace github.com/urunc-dev/urunc =>
#                       github.com/NOFireAI/urunc_fork
#                       v0.8.2-0.20261205094135-ce4d45380e4e
#   boot-assets/PINS  URUNC_REF
#
# Bump all three in one change. They are one pin written down three times
# because three different things are built from it, and the agent wire protocol
# is a contract between them: the urunit-agent compiled in here has to speak
# what hull's exec path expects, and what the boot bundle's initrd carries.
#
# This was a floating branch (darwin/converge) while the other two were on a
# commit -- and on a different line entirely, so the agent baked into every
# published, signed guest image was built from source that hull had never been
# compiled against. boot-assets/PINS describes what that looks like from the
# outside: a guest that boots and then refuses to exec. Nothing about the
# signature on those images was wrong; a signature says who built an artifact,
# not that it agrees with the one next to it.
#
# boot-assets' ci/check-pin-coherence.sh compares the three. boot-assets moves
# first and publishes; it fails on a pin that is wrong there and names any of
# the other two that has not followed yet, so a bump that misses one of them
# stops being something you find out about from a guest.
URUNC_REF   ?= ce4d45380e4e25dcfd64e2e26ae75a1c8aceaf16

URUNIT_REPO ?= https://github.com/NOFireAI/urunit
# A commit, for the same reason URUNC_REF is one: this is PID 1 in every
# published, signed guest image, and while it was a branch two builds of the
# same commit of this repository could ship two different inits.
#
# It is the commit boot-assets/PINS pins as URUNIT_REF, and the one URUNC_REF
# pins in packaging/container-initrd/urunit.pin:
#
#   boot-assets/PINS  URUNIT_REF
#
# It reads the urunit.conf that URUNC_REF writes, so the two move together.
# It is on nofire, which carries our stack on top of upstream urunit: one early
# init, /init, on every host, the host name from /urunc-hostname, and EMBED,
# which a build that passes no EMBED, as this one is, leaves out.
# boot-assets' ci/check-pin-coherence.sh compares this URUNIT_REF with PINS
# too.
URUNIT_REF  ?= 1fc32bd3e8602b87b26101241e9d2ec2a11b6ed0

BUILD_DIR   := dist

# Both platforms currently boot on the kernel bunny bundles. Swapping in one of
# the published profiles (ghcr.io/brig-sh/kernel:<profile>, built by
# ../../kernel/build-kernel.sh) is the next step and is not wired up here yet.
#
# An earlier attempt passed the kernel to bunny as a --build-arg. It does not
# take: the image built fine and silently shipped bunny's kernel anyway, which
# is why `check` below now compares what is in the image against what we
# staged. The mechanism that does work is a COPY over /.boot/kernel in the
# overlay.

# The image has to actually run as the uid it was built for.
#
# This is not paranoia, it is the same silent substitution the kernel check
# below exists for. bunny, the BuildKit frontend the bootable variant is built
# with, ignores --build-arg: `make bunny AGENT_UID=1000` produces a perfectly
# healthy image that still has the agent on 501, and every other assertion in
# this file passes on it. Measured, not assumed -- the plain-docker `stock`
# build of the same Dockerfile on the same commit comes out on 1000.
#
# So a bootable image cannot take AGENT_UID today, and this is what says so
# rather than letting a mislabelled image reach a registry.
define assert_uid
	@docker run --rm --platform $(PLATFORM) --entrypoint /bin/sh $(1) -c '\
		set -e; \
		got="$$(id -u)"; gotg="$$(id -g)"; \
		if [ "$$got" != "$(AGENT_UID)" ]; then \
			echo "$(1) runs as uid $$got, but was built for $(AGENT_UID)"; \
			echo "if this is the bootable variant: bunny ignores --build-arg,"; \
			echo "so only the stock build can take a non-default AGENT_UID"; \
			exit 1; \
		fi; \
		echo "ok: runs as uid $$got gid $$gotg ($$(id -un))"'
endef

# The toolchains come from agent-base, and so does the script that checks
# them. It runs again here as each image's own user, because the account is
# created at the agent layer, and an account that cannot reach a toolchain or
# sudo is a broken image whatever the base looks like.
define check_toolchain
	@docker run --rm -i --network none --platform $(PLATFORM) --entrypoint /bin/sh $(1) -s < ../agent-base/check-toolchain.sh
endef

# An image can add checks of its own: images/<agent>/check-cli.sh, piped into
# the image and run by /bin/sh as the runtime user, in `check` and in
# `check-stock` alike. codex uses it because `codex --version` passes on an
# install that cannot start its TUI. An image without the file skips it.
# It runs with no network, so a check that passes here does not depend on
# reaching anything upstream.
define check_cli
	$(if $(wildcard check-cli.sh),@docker run --rm -i --network none --platform $(PLATFORM) --entrypoint /bin/sh $(1) -s < check-cli.sh)
endef

# The image has to be built on the agent-base we just built. Its layers must
# start with the base's layers, in order. bunny cannot be told which base to
# use, and pulls the published one when the local tag is missing or names
# another arch. That image boots fine and carries a toolchain from another
# commit, so this check exists to catch it.
#
# Each inspect is checked on its own. Make runs the recipe without -e, so a
# failed inspect would leave an empty string, and every image starts with "".
define assert_on_base
	@base="$$(docker image inspect -f '{{range .RootFS.Layers}}{{.}} {{end}}' $(AGENT_BASE))" \
		&& [ -n "$$base" ] \
		|| { echo "$(AGENT_BASE) is not in the local image store"; exit 1; }; \
	img="$$(docker image inspect -f '{{range .RootFS.Layers}}{{.}} {{end}}' $(1))" \
		|| { echo "$(1) is not in the local image store"; exit 1; }; \
	case "$$img" in \
		"$$base"*) echo "ok: $(1) is built on the local $(AGENT_BASE)" ;; \
		*) echo "$(1) is not built on the local $(AGENT_BASE)"; exit 1 ;; \
	esac
endef

# Resolved lazily: an explicit *_SRC wins, otherwise use the checkout that
# the `sources` target clones into dist/src.
urunc_src   = $(if $(URUNC_SRC),$(abspath $(URUNC_SRC)),$(CURDIR)/$(BUILD_DIR)/src/urunc)
urunit_src  = $(if $(URUNIT_SRC),$(abspath $(URUNIT_SRC)),$(CURDIR)/$(BUILD_DIR)/src/urunit)

.PHONY: all build sources agent-base bunny binaries overlay check push clean \
        stock check-stock push-stock

all: build check push

build: agent-base bunny binaries overlay

# The shared base, built for PLATFORM and tagged as AGENT_BASE. Cached after
# the first build, so running it before every agent build costs seconds.
#
# AGENT_BASE_PREBUILT=1 skips the build and uses an AGENT_BASE already in the
# local image store. CI sets it: the base job builds the base once per arch
# and hands it to every agent job as an artifact, which they `docker load`.
# The image must match PLATFORM, and assert_on_base still checks the result.
AGENT_BASE_PREBUILT ?=

agent-base:
ifneq ($(AGENT_BASE_PREBUILT),)
	@arch="$$(docker image inspect -f '{{.Os}}/{{.Architecture}}' $(AGENT_BASE) 2>/dev/null)" \
		|| { echo "AGENT_BASE_PREBUILT is set, but $(AGENT_BASE) is not loaded"; exit 1; }; \
	[ "$$arch" = "$(PLATFORM)" ] \
		|| { echo "$(AGENT_BASE) is $$arch, not $(PLATFORM)"; exit 1; }; \
	echo "using prebuilt $(AGENT_BASE) ($$arch)"
else
	$(MAKE) -C ../agent-base build \
		PLATFORM=$(PLATFORM) REVISION=$(REVISION) AGENT_BASE=$(AGENT_BASE)
endif

# 0. guest-init sources, unless the caller pointed at their own checkouts.
#
# `git init` + `fetch --depth 1 <ref>` rather than `clone --depth 1 -b <ref>`:
# -b takes a branch or a tag and refuses a commit, so neither ref could be
# checked out at all with the previous form -- which is the mechanical reason
# they stayed on floating branches. The fetch form takes a commit or a branch
# name equally; both are commits now, and a branch would still work if one ever
# had to go back to being one.
define clone_at
	git init -q $(2) && \
	git -C $(2) remote add origin $(1) && \
	git -C $(2) fetch -q --depth 1 origin $(3) && \
	git -C $(2) checkout -q FETCH_HEAD
endef

sources:
	@test -n "$(URUNC_SRC)"  || test -d "$(urunc_src)"  || \
		{ $(call clone_at,$(URUNC_REPO),$(urunc_src),$(URUNC_REF)); }
	@test -n "$(URUNIT_SRC)" || test -d "$(urunit_src)" || \
		{ $(call clone_at,$(URUNIT_REPO),$(urunit_src),$(URUNIT_REF)); }

# 1. bunny image, FROM the local agent-base. The #syntax line in the
#    Dockerfile makes BuildKit package the result as a bootable image: guest
#    kernel under /.boot, urunc annotations, rootfs. bunny ignores every
#    --build-arg, AGENT_BASE included, so FROM takes the Dockerfile default.
bunny:
	DOCKER_BUILDKIT=1 docker build --platform $(PLATFORM) \
		--build-arg AGENT_UID=$(AGENT_UID) \
		--provenance=false --sbom=false \
		-t $(BUNNY_TAG) -f Dockerfile .

# 2. guest binaries, each compiled natively inside a container of the target
#    platform from a read-only mount of the checkout. -buildvcs=false because
#    the mount is a git repo the in-container user does not own, so git exits
#    128 and Go's VCS stamping would fail the build.
binaries: $(BUILD_DIR)/urunit-agent $(BUILD_DIR)/urunit

$(BUILD_DIR)/urunit-agent: | $(BUILD_DIR)
	$(MAKE) sources
	docker run --rm --platform $(PLATFORM) \
		-v $(urunc_src):/src:ro -v $(CURDIR)/$(BUILD_DIR):/out \
		golang:1.26 bash -euc \
		'cd /src && CGO_ENABLED=0 go build -buildvcs=false -o /out/urunit-agent ./cmd/urunit-agent'

$(BUILD_DIR)/urunit: | $(BUILD_DIR)
	$(MAKE) sources
	docker run --rm --platform $(PLATFORM) \
		-v $(urunit_src):/src:ro -v $(CURDIR)/$(BUILD_DIR):/out \
		ubuntu:24.04 bash -euc '\
			apt-get update -qq && apt-get install -y -qq --no-install-recommends make gcc libc6-dev >/dev/null; \
			cp -r /src /build && make -C /build static >/dev/null && cp /build/dist/urunit_static /out/urunit'

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

# 3. overlay the guest binaries onto the base. A plain docker build, on
#    purpose: bunny injects its own stock urunit, which the agent-capable one
#    has to override, and a plain build inherits bunny's kernel and urunc
#    annotations untouched.
overlay:
	@test -f $(BUILD_DIR)/urunit -a -f $(BUILD_DIR)/urunit-agent \
		|| { echo "run 'make binaries' first"; exit 1; }
	DOCKER_BUILDKIT=1 docker build --platform $(PLATFORM) \
		--build-arg BASE=$(BUNNY_TAG) \
		--build-arg SOURCE_URL=$(SOURCE_URL) \
		--build-arg REVISION=$(REVISION) \
		--provenance=false --sbom=false \
		-t $(IMAGE) -f Dockerfile.overlay .

# 4. assert the thing we are about to publish is actually bootable and
#    actually carries the agent. This is not a boot test -- it cannot be, off
#    an Apple Silicon host -- but it catches the failures that would otherwise
#    ship silently: an overlay that dropped bunny's kernel or its urunc
#    metadata, or a CLI installed somewhere the unprivileged user cannot run
#    it from.
#
# bunny records the urunc metadata in /urunc.json (base64 values), not in
# image labels, which is why the overlay's plain `FROM` keeps it -- but that
# is worth asserting rather than assuming, since a dropped urunc.json still
# produces a perfectly good-looking container image that simply never boots.
#
# The CLI check runs as the image's own user, not root: an agent installed
# under a root-only path passes `test -x` and then fails at boot.
check:
	@echo "==> checking $(IMAGE)"
	@docker run --rm --platform $(PLATFORM) --entrypoint /bin/sh --user root $(IMAGE) -c '\
		set -e; \
		test -s /urunit       || { echo "missing /urunit"; exit 1; }; \
		test -s /urunit-agent || { echo "missing /urunit-agent"; exit 1; }; \
		test -s /.boot/kernel || { echo "missing guest kernel"; exit 1; }; \
		grep -q com.urunc.unikernel.binary /urunc.json \
			|| { echo "no urunc metadata -- the overlay dropped bunny/urunc.json"; exit 1; }; \
		echo "ok: kernel + urunit + urunit-agent + urunc.json"'
	@docker run --rm --platform $(PLATFORM) --entrypoint /bin/sh $(IMAGE) -c '\
		set -e; command -v $(CLI) >/dev/null || { echo "$(CLI) not on the runtime user PATH"; exit 1; }; \
		echo "ok: $(CLI) runnable as $$(id -un)"'
	$(call check_cli,$(IMAGE))
	$(call assert_uid,$(IMAGE))
	$(call assert_on_base,$(IMAGE))
	$(call check_toolchain,$(IMAGE))
	@# If a kernel was staged for this build, the image must actually be
	@# carrying it. Asserting only that /.boot/kernel is non-empty is not
	@# enough: a staged kernel that never lands leaves bunny's default in
	@# place, the image looks perfectly healthy, and the build silently
	@# shipped something other than what it compiled. That happened.
	@if [ -s $(BUILD_DIR)/kernel ]; then \
		want=$$( (sha256sum $(BUILD_DIR)/kernel 2>/dev/null || shasum -a 256 $(BUILD_DIR)/kernel) | cut -d' ' -f1 ); \
		got=$$(docker run --rm --platform $(PLATFORM) --entrypoint /bin/sh --user root $(IMAGE) \
			-c 'sha256sum /.boot/kernel' | cut -d' ' -f1); \
		if [ "$$want" != "$$got" ]; then \
			echo "the image is not carrying the kernel we staged"; \
			echo "  staged:   $$want"; \
			echo "  in image: $$got"; \
			exit 1; \
		fi; \
		echo "ok: /.boot/kernel matches $(BUILD_DIR)/kernel"; \
	fi

push:
	docker save $(IMAGE) -o $(BUILD_DIR)/image.tar
	crane push $(BUILD_DIR)/image.tar $(IMAGE)
	rm -f $(BUILD_DIR)/image.tar

# --- the stock variant -----------------------------------------------------
#
# Strip the `#syntax=` directive and BuildKit stops using bunny as its
# frontend, so the very same Dockerfile produces an ordinary OCI image. No
# overlay stage either: urunit and urunit-agent are guest-init binaries with
# nothing to do in a container.
#
# The labels are applied here rather than inherited, because the overlay is
# what carries them for the bootable variant and this variant skips it.
stock: agent-base | $(BUILD_DIR)
	sed '/^#[[:space:]]*syntax=/d' Dockerfile > $(BUILD_DIR)/Dockerfile.stock
	DOCKER_BUILDKIT=1 docker build --platform $(PLATFORM) \
		--build-arg AGENT_BASE=$(AGENT_BASE) \
		--build-arg AGENT_UID=$(AGENT_UID) \
		$(account_args) \
		$(version_args) \
		--provenance=false --sbom=false \
		--label org.opencontainers.image.source="$(SOURCE_URL)" \
		--label org.opencontainers.image.revision="$(REVISION)" \
		--label org.opencontainers.image.licenses="Apache-2.0" \
		--label sh.brig.agent="$(AGENT)" \
		--label sh.brig.agent.cli="$(CLI)" \
		--label sh.brig.variant="stock" \
		-t $(STOCK_IMAGE) -f $(BUILD_DIR)/Dockerfile.stock .

# The mirror image of `check`: there, the microVM machinery must be present;
# here it must be absent. Asserting the absence is the point of the variant --
# an image that quietly kept a 50MB guest kernel would still run fine under
# docker and nobody would notice.
check-stock:
	@echo "==> checking $(STOCK_IMAGE)"
	@docker run --rm --platform $(PLATFORM) --entrypoint /bin/sh --user root $(STOCK_IMAGE) -c '\
		set -e; \
		for p in /.boot/kernel /urunc.json /urunit /urunit-agent; do \
			if [ -e "$$p" ]; then echo "stock image still carries $$p"; exit 1; fi; \
		done; \
		echo "ok: no kernel, no urunc.json, no urunit"'
	@docker run --rm --platform $(PLATFORM) --entrypoint /bin/sh $(STOCK_IMAGE) -c '\
		set -e; command -v $(CLI) >/dev/null || { echo "$(CLI) not on the runtime user PATH"; exit 1; }; \
		echo "ok: $(CLI) runnable as $$(id -un)"'
	$(call check_cli,$(STOCK_IMAGE))
	$(call assert_uid,$(STOCK_IMAGE))
	$(call assert_on_base,$(STOCK_IMAGE))
	$(call check_toolchain,$(STOCK_IMAGE))

push-stock:
	docker save $(STOCK_IMAGE) -o $(BUILD_DIR)/stock.tar
	crane push $(BUILD_DIR)/stock.tar $(STOCK_IMAGE)
	rm -f $(BUILD_DIR)/stock.tar

clean:
	rm -rf $(BUILD_DIR)
	-docker rmi $(BUNNY_TAG) $(IMAGE) 2>/dev/null || true
