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

# pi (Earendil Works) in a bootable guest image.
#
# The #syntax line above is what makes this more than a container: the bunny
# BuildKit frontend packages the result as a microVM image -- guest kernel
# under /.boot, urunc annotations, rootfs -- so brig can boot it directly.
# Drop that line and you get an ordinary OCI image, which is also fine.
#
# No platform pin on the FROM, so the build follows --platform and the one
# Dockerfile serves arm64 and amd64; the package is architecture-independent
# JavaScript.

# The toolchains, the locale and add-agent-user come from ../agent-base.
# bunny ignores --build-arg, so the bootable build always starts from this
# default. The stock build takes the AGENT_BASE that agent.mk passes.
ARG AGENT_BASE=ghcr.io/brig-sh/agent-base:latest
FROM ${AGENT_BASE}

# The account the agent runs as. ../agent-base/add-agent-user has the uid
# handling. AGENT_USER is declared here, not beside the USER line at the
# bottom, because this step needs it: for root the helper creates no account.
ARG AGENT_UID=501
ARG AGENT_USER=pi
RUN add-agent-user "${AGENT_USER}" "${AGENT_UID}"

# fd-find and ripgrep are pi's, not the agent's in general: its `find` tool is
# fd underneath and `grep` is ripgrep. It probes the system first and otherwise
# downloads them from GitHub releases into its own bin dir -- a download every
# fresh guest would pay for, and one that fails outright wherever egress is
# restricted. They sit in their own layer, ahead of the npm one, so a pi
# version bump does not re-run apt-get update. Ubuntu installs fd as `fdfind`,
# which pi's probe accepts; the symlink is for humans at the shell.
RUN apt-get update && apt-get install -y --no-install-recommends \
    fd-find ripgrep \
 && rm -rf /var/lib/apt/lists/* \
 && ln -sf "$(command -v fdfind)" /usr/local/bin/fd \
 && fd --version && rg --version

# Installed globally, outside /home, so the host directory mounted over
# /home/pi at boot cannot shadow it.
#
# The trailing --version doubles as the install's own sanity check: npm only
# WARNS on an engines mismatch (EBADENGINE, exit 0), so running the CLI is
# what actually fails the build when a release needs a newer node than this
# image carries. The chmod keeps the tree readable for the unprivileged
# runtime user: npm installs as root here, and the guest does not run as root.
# Unpinned so a rebuild picks up the current CLI; set a version to pin.
ARG PI_VERSION=latest
RUN npm install -g @earendil-works/pi-coding-agent@${PI_VERSION} \
 && npm cache clean --force \
 && rm -rf /root/.npm /tmp/* \
 && pi --version \
 && chmod -R a+rX /usr/lib/node_modules

# No credential is baked, here or in any image in this repo. pi authenticates
# at runtime -- `/login` in the TUI, or a provider key passed in by the host --
# and the resulting state lands in ~/.pi/agent/auth.json, inside the home
# directory, which is exactly what brig persists.

# The account the image ends on. `pi` is the answer on a root brig install:
# the agent is the host's own user and the workspace stays that user's.
#
# A rootless install inverts it. rootlesskit maps container uid 0 to the
# invoking user and 1..65536 to that user's subuid range, so a guest on 501
# lands on a host id that owns nothing: the monitor cannot open /dev/kvm and
# the guest cannot write the workspace that is its own home. On root the
# guest is the invoking user, and the files it writes arrive owned by that
# user.
#
# Like AGENT_UID above, this reaches the stock build only. bunny ignores
# --build-arg, so the bootable variant stays on `pi` whatever is passed
# here, and `check` asserts that rather than trusting it.
ARG AGENT_HOME=/home/pi
USER ${AGENT_USER}
WORKDIR ${AGENT_HOME}
CMD ["/bin/bash"]
