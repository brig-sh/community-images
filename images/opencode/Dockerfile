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

# opencode (OSS, provider-agnostic) in a bootable guest image.
#
# The #syntax line above is what makes this more than a container: the bunny
# BuildKit frontend packages the result as a microVM image -- guest kernel
# under /.boot, urunc annotations, rootfs -- so brig can boot it directly.
# Drop that line and you get an ordinary OCI image, which is also fine.
#
# No platform pin on the FROM, so the build follows --platform and the one
# Dockerfile serves arm64 and amd64; the release asset is chosen from the
# build architecture below.

# The toolchains, the locale and add-agent-user come from ../agent-base.
# bunny ignores --build-arg, so the bootable build always starts from this
# default. The stock build takes the AGENT_BASE that agent.mk passes.
ARG AGENT_BASE=ghcr.io/brig-sh/agent-base:latest
FROM ${AGENT_BASE}

# The account the agent runs as. ../agent-base/add-agent-user has the uid
# handling. AGENT_USER is declared here, not beside the USER line at the
# bottom, because this step needs it: for root the helper creates no account.
ARG AGENT_UID=501
ARG AGENT_USER=opencode
RUN add-agent-user "${AGENT_USER}" "${AGENT_UID}"

# opencode publishes a single self-contained binary per platform, so the CLI
# itself needs nothing from the node installed above -- the npm package is a
# launcher around the same artifact. Taken straight from the GitHub release
# rather than through the install script, so the version is pinned and the
# fetch is auditable.
# The glibc build, not -musl, because this is Ubuntu.
#
# Installed to /usr/local/bin rather than the home directory, because a host
# directory gets mounted over /home/opencode at boot.
# "latest" resolves the newest release at build time; set an explicit version
# to pin. See the codex image for the reasoning.
ARG OPENCODE_VERSION=latest
RUN arch="$(dpkg --print-architecture)" \
 && case "$arch" in \
      arm64) oarch=linux-arm64 ;; \
      amd64) oarch=linux-x64 ;; \
      *) echo "unsupported architecture: $arch" >&2; exit 1 ;; \
    esac \
 && ver="$OPENCODE_VERSION" \
 && if [ "$ver" = latest ]; then \
      ver="$(curl -fsSL https://api.github.com/repos/sst/opencode/releases/latest \
             | sed -n 's/.*"tag_name" *: *"v\([^"]*\)".*/\1/p' | head -1)"; \
      [ -n "$ver" ] || { echo "could not resolve the latest opencode release" >&2; exit 1; }; \
      echo "opencode: resolved latest to $ver"; \
    fi \
 && curl -fsSL -o /tmp/opencode.tar.gz \
      "https://github.com/sst/opencode/releases/download/v${ver}/opencode-${oarch}.tar.gz" \
 && mkdir -p /tmp/opencode-x && tar -xzf /tmp/opencode.tar.gz -C /tmp/opencode-x \
 && install -m 0755 /tmp/opencode-x/opencode /usr/local/bin/opencode \
 && rm -rf /tmp/opencode.tar.gz /tmp/opencode-x \
 && /usr/local/bin/opencode --version

# No credential is baked, here or in any image in this repo. opencode is
# provider-agnostic: the key for whichever provider you point it at arrives
# at runtime from the host, and `opencode auth login` state lives in the home
# directory, which is exactly what brig persists.

# The account the image ends on. `opencode` is the answer on a root brig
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
# --build-arg, so the bootable variant stays on `opencode` whatever is passed
# here, and `check` asserts that rather than trusting it.
ARG AGENT_HOME=/home/opencode
USER ${AGENT_USER}
WORKDIR ${AGENT_HOME}
CMD ["/bin/bash"]
