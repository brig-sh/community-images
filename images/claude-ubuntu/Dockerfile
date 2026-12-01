#syntax=harbor.nbfc.io/nubificus/bunny:latest@sha256:f4e9d86375f6975600d3c569a717ee9c6b2d9d5f607ad1d4a49daa05d8cf3893

# Pinned by digest, not by :latest.
#
# This line is not a base image, it is the BuildKit frontend: BuildKit fetches
# it and hands it this Dockerfile, and whatever comes back decides what the
# resulting image contains. It is arbitrary code with total authority over the
# artifact, pulled from a registry that is neither GitHub nor Sigstore, and
# :latest is a tag whoever controls that registry can move at any time.
#
# The signature does not cover this. Signing attests who built the image and
# from which workflow -- never what went into it -- so an image built by a
# swapped frontend signs cleanly, verifies cleanly, and contains whatever the
# frontend decided to put there.
#
# Bump deliberately, and resolve the digest rather than copying one:
#   crane digest harbor.nbfc.io/nubificus/bunny:latest

# Claude Code (Anthropic) on Ubuntu's own account, in a bootable guest image.
#
# The #syntax line above is what makes this more than a container: the bunny
# BuildKit frontend packages the result as a microVM image -- guest kernel
# under /.boot, urunc annotations, rootfs -- so brig can boot it directly.
# Drop that line and you get an ordinary OCI image, which is also fine.
#
# This is claude-code with one difference: it creates no user. ubuntu:24.04
# already ships `ubuntu` on 1000:1000, the first human user on a Linux host,
# so the account the agent needs is already there and already on the uid that
# matches whoever is running brig.
#
# That difference is worth a whole image because of how the uid reaches the
# guest. hull resolves the image's configured user against the image's own
# /etc/passwd and hands the pair to the VMM as --fs-uid/--fs-gid, and that is
# what the shared home is presented as inside the guest. claude-code gets its
# uid from a build argument -- and bunny, the frontend above, ignores
# --build-arg, so the bootable variant is stuck on that ARG's default however
# it is invoked. Nothing here reads a build argument, so the bootable and the
# stock variant land on 1000 by construction rather than by hoping.
#
# No platform pin on the FROM, so the build follows --platform and the one
# Dockerfile serves arm64 and amd64; the installer resolves the architecture
# at build time.

# The toolchains, the locale and add-agent-user come from ../agent-base.
# bunny ignores --build-arg, so the bootable build always starts from this
# default. The stock build takes the AGENT_BASE that agent.mk passes.
ARG AGENT_BASE=ghcr.io/brig-sh/agent-base:latest
FROM ${AGENT_BASE}

# No user is created. `ubuntu` is already here on 1000:1000, and taking it as
# it is keeps uid and gid both on 1000 -- useradd could not reach gid 1000
# without deleting that group first, which is why claude-code's 501 build ends
# up on gid 1001.
#
# Brig derives the guest account from a profile's `guestHome:` by taking the
# last path element and has no field to set it separately, so a profile for
# this image says `guestHome: /home/ubuntu`.
#
# add-agent-user keeps an account that already sits on the requested uid, so
# this only adds /work and the sudoers drop-in. Its arguments are literals,
# not build arguments, so both variants land on 1000.
RUN add-agent-user ubuntu 1000

# The native Claude Code binary. Installed to /usr/local/bin rather than left
# where the installer puts it (~/.local/bin), because a host directory gets
# mounted over /home/ubuntu at boot -- anything under the home disappears.
#
# "latest" takes Anthropic's newest release at build time, because Claude Code
# ships support for a new model in a point release and the stable channel
# trails it. Pass "stable" or an exact version to pin. The in-guest
# auto-updater is off either way, so whatever is baked here is what runs until
# the next rebuild.
#
# Run as `ubuntu` rather than as root: the installer writes into $HOME and
# resolves its own platform, and running it as the account that will use it is
# the shape it expects. The binary is then moved out of the home as root,
# because the home is what the mount covers.
ARG CLAUDE_VERSION=latest
USER ubuntu
RUN curl -fsSL https://claude.ai/install.sh | bash -s -- "${CLAUDE_VERSION}" \
 && /home/ubuntu/.local/bin/claude --version
USER root
RUN install -m 0755 "$(readlink -f /home/ubuntu/.local/bin/claude)" /usr/local/bin/claude \
 && rm -rf /home/ubuntu/.local /home/ubuntu/.claude* \
 && /usr/local/bin/claude --version

# No credential is baked, here or in any image in this repo. Claude Code
# authenticates at runtime (`claude` walks you through it) and the resulting
# state lives in the home directory, which is exactly what brig persists.
ENV DISABLE_AUTOUPDATER=1 \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1

# The account the image ends on. `ubuntu` is the answer on a root brig install:
# container uid 1000 is the host's own 1000, so the workspace is the user's and
# stays that way.
#
# A rootless install inverts it. rootlesskit maps container uid 0 to the
# invoking user and 1..65536 to that user's subuid range, so a guest on 1000
# lands on a host id that owns nothing: the monitor cannot open /dev/kvm and
# the guest cannot write the workspace that is its own home. On root the guest
# is the invoking user, and the files it writes arrive owned by that user.
#
# Like AGENT_UID elsewhere in this repo, this reaches the stock build only.
# bunny ignores --build-arg, so the bootable variant stays on `ubuntu` whatever
# is passed here, and `check` asserts that rather than trusting it.
ARG AGENT_USER=ubuntu
ARG AGENT_HOME=/home/ubuntu
USER ${AGENT_USER}
WORKDIR ${AGENT_HOME}
CMD ["/bin/bash"]
