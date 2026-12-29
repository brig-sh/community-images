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

# Grok CLI (xAI) in a bootable guest image.
#
# The #syntax line above is what makes this more than a container: the bunny
# BuildKit frontend packages the result as a microVM image -- guest kernel
# under /.boot, urunc annotations, rootfs -- so brig can boot it directly.
# Drop that line and you get an ordinary OCI image, which is also fine.
#
# No platform pin on the FROM, so the build follows --platform and the one
# Dockerfile serves arm64 and amd64; npm resolves the per-platform binary at
# install time.

# The toolchains, the locale and add-agent-user come from ../agent-base.
# bunny ignores --build-arg, so the bootable build always starts from this
# default. The stock build takes the AGENT_BASE that agent.mk passes.
ARG AGENT_BASE=ghcr.io/brig-sh/agent-base:latest
FROM ${AGENT_BASE}

# The account the agent runs as. ../agent-base/add-agent-user has the uid
# handling. AGENT_USER is declared here, not beside the USER line at the
# bottom, because this step needs it: for root the helper creates no account.
ARG AGENT_UID=501
ARG AGENT_USER=grok
RUN add-agent-user "${AGENT_USER}" "${AGENT_UID}"

# Installed globally, outside /home, so the host directory mounted over
# /home/grok at boot cannot shadow it. Pinned -- bump deliberately.
#
# The trailing --version does two jobs: it sanity-checks the install, and it
# warms the launcher's unpack of the platform binary while we are still root.
# The chmod then keeps the unpacked artifacts readable for the unprivileged
# runtime user, which is what actually runs the agent.
# Unpinned so a rebuild picks up the current CLI; set a version to pin.
ARG GROK_VERSION=latest
RUN npm install -g @xai-official/grok@${GROK_VERSION} \
 && npm cache clean --force \
 && rm -rf /root/.npm /tmp/* \
 && grok --version \
 && chmod -R a+rX /usr/lib/node_modules

# No credential is baked, here or in any image in this repo. The provider key
# arrives at runtime as XAI_API_KEY, forwarded by the host.

# The account the image ends on. `grok` is the answer on a root brig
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
# --build-arg, so the bootable variant stays on `grok` whatever is passed
# here, and `check` asserts that rather than trusting it.
ARG AGENT_HOME=/home/grok
USER ${AGENT_USER}
WORKDIR ${AGENT_HOME}
CMD ["/bin/bash"]
