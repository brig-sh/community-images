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

# Cursor Agent (Cursor) in a bootable guest image.
#
# NOT PUBLISHED. This Dockerfile builds and is tested in CI, but the image is
# deliberately kept out of the default publish set: republishing Cursor's
# binary in an image we host is a redistribution question their terms have to
# answer first, and that check is still open. Build it yourself today --
# `make -C images/cursor build` fetches the CLI straight from Cursor and
# never touches our registry -- and it joins the published set once the terms
# are cleared.
#
# The #syntax line above is what makes this more than a container: the bunny
# BuildKit frontend packages the result as a microVM image -- guest kernel
# under /.boot, urunc annotations, rootfs -- so brig can boot it directly.
# Drop that line and you get an ordinary OCI image, which is also fine.
#
# No platform pin on the FROM, so the build follows --platform and the one
# Dockerfile serves arm64 and amd64; the download is chosen from the build
# architecture below.

# The toolchains, the locale and add-agent-user come from ../agent-base.
# bunny ignores --build-arg, so the bootable build always starts from this
# default. The stock build takes the AGENT_BASE that agent.mk passes.
ARG AGENT_BASE=ghcr.io/brig-sh/agent-base:latest
FROM ${AGENT_BASE}

# The account the agent runs as. ../agent-base/add-agent-user has the uid
# handling. AGENT_USER is declared here, not beside the USER line at the
# bottom, because this step needs it: for root the helper creates no account.
ARG AGENT_UID=501
ARG AGENT_USER=cursor
RUN add-agent-user "${AGENT_USER}" "${AGENT_UID}"

# The agent package, fetched from the same URL cursor.com/install resolves to
# but with the version pinned here rather than whatever the script points at
# today -- a piped installer that moves under you is not a reproducible
# build. The tarball is a directory of files around the cursor-agent binary,
# so the whole tree lands in /usr/local/share and only the entry point is
# linked onto PATH.
#
# Under /usr/local rather than the home directory, because a host directory
# gets mounted over /home/cursor at boot. `agent` is the current name and
# `cursor-agent` the legacy one; the installer creates both, so we do too.
ARG CURSOR_VERSION=2026.08.11-e8db854
RUN arch="$(dpkg --print-architecture)" \
 && case "$arch" in \
      arm64) carch=arm64 ;; \
      amd64) carch=x64 ;; \
      *) echo "unsupported architecture: $arch" >&2; exit 1 ;; \
    esac \
 && mkdir -p /usr/local/share/cursor-agent \
 && curl -fsSL \
      "https://downloads.cursor.com/lab/${CURSOR_VERSION}/linux/${carch}/agent-cli-package.tar.gz" \
    | tar --strip-components=1 -xzf - -C /usr/local/share/cursor-agent \
 && chmod -R a+rX /usr/local/share/cursor-agent \
 && chmod 0755 /usr/local/share/cursor-agent/cursor-agent \
 && ln -s /usr/local/share/cursor-agent/cursor-agent /usr/local/bin/cursor-agent \
 && ln -s /usr/local/share/cursor-agent/cursor-agent /usr/local/bin/agent \
 && /usr/local/bin/cursor-agent --version

# No credential is baked, here or in any image in this repo. Sign in at
# runtime with `cursor-agent login`; the resulting state lives in the home
# directory, which is exactly what brig persists.

# The account the image ends on. `cursor` is the answer on a root brig
# install: the agent is the host's own user and the workspace stays that
# user's.
#
# A rootless install inverts it. rootlesskit maps container uid 0 to the
# invoking user and 1..65536 to that user's subuid range, so a guest on 501
# lands on a host id that owns nothing: the monitor cannot open /dev/kvm and
# the guest cannot write the workspace that is its own home. On root the
# guest is the invoking user, and the files it writes arrive owned by that
# user.
#
# Like AGENT_UID above, this reaches the stock build only. bunny ignores
# --build-arg, so the bootable variant stays on `cursor` whatever is passed
# here, and `check` asserts that rather than trusting it.
ARG AGENT_HOME=/home/cursor
USER ${AGENT_USER}
WORKDIR ${AGENT_HOME}
CMD ["/bin/bash"]
