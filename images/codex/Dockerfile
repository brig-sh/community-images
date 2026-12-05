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

# Codex (OpenAI) in a bootable guest image.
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
ARG AGENT_USER=codex
RUN add-agent-user "${AGENT_USER}" "${AGENT_UID}"

# Codex from the package attached to the upstream GitHub release. codex
# itself is a static musl binary, so it needs nothing from the node installed
# above.
#
# The package, not the bare codex-<triple>.tar.gz binary. Since 0.156 the
# TUI starts a background app server before it draws anything, and installs
# that server from the package the running CLI came from. A bare binary has
# none, and codex exits with "this CLI has no complete local package". The
# package is bin/codex plus codex-package.json and the helpers codex checks
# for; check-cli.sh asserts that layout.
#
# Under /usr/local/lib rather than the home directory, because a host
# directory gets mounted over the home at boot. That also rules out upstream's
# standalone installer, which puts the package under ~/.codex. On its first
# start codex copies the package into ~/.codex itself.
#
# /usr/local/bin/codex is a symlink into the package. codex resolves its own
# path through /proc/self/exe, so it still finds the manifest. Nothing else
# goes into the package directory: codex hashes the whole tree, and refuses
# it if a directory in it is a link.
#
# --no-same-owner because the archive's entries belong to the upstream build
# user, and tar as root keeps that owner by default. a+rX because the first
# start reads every file in the package as the runtime user.
#
# The asset name is a Rust target triple; map the dpkg architecture onto it
# so one Dockerfile covers both. The download is checked against the
# release's own SHA256SUMS. That proves the file arrived intact, not who made
# it. When no line matches, sha256sum -c reads nothing and fails the layer.
#
# "latest" resolves the newest release at build time; set an explicit version
# to pin. Unpinned by default so a rebuild picks up the current CLI -- the
# whole point of rebuilding these images -- and the resolved version is echoed
# into the log so a build can still be traced back to what it installed. The
# version is resolved once, so the package and its SHA256SUMS come from the
# same release. `make check` runs check-cli.sh before anything is pushed, so a
# release whose package codex rejects fails the build instead of reaching the
# registry.
ARG CODEX_VERSION=latest
RUN arch="$(dpkg --print-architecture)" \
 && case "$arch" in \
      arm64) rarch=aarch64 ;; \
      amd64) rarch=x86_64 ;; \
      *) echo "unsupported architecture: $arch" >&2; exit 1 ;; \
    esac \
 && ver="$CODEX_VERSION" \
 && if [ "$ver" = latest ]; then \
      ver="$(curl -fsSL https://api.github.com/repos/openai/codex/releases/latest \
             | sed -n 's/.*"tag_name" *: *"rust-v\([^"]*\)".*/\1/p' | head -1)"; \
      [ -n "$ver" ] || { echo "could not resolve the latest codex release" >&2; exit 1; }; \
      echo "codex: resolved latest to $ver"; \
    fi \
 && url="https://github.com/openai/codex/releases/download/rust-v${ver}" \
 && asset="codex-package-${rarch}-unknown-linux-musl.tar.gz" \
 && mkdir -p /tmp/codex && cd /tmp/codex \
 && curl -fsSL -O "${url}/${asset}" -O "${url}/codex-package_SHA256SUMS" \
 && grep "  ${asset}\$" codex-package_SHA256SUMS | sha256sum -c - \
 && mkdir -p /usr/local/lib/codex \
 && tar -xzf "$asset" --no-same-owner -C /usr/local/lib/codex \
 && chmod -R a+rX /usr/local/lib/codex \
 && ln -s ../lib/codex/bin/codex /usr/local/bin/codex \
 && cd / && rm -rf /tmp/codex \
 && codex --version

# No credential is baked, here or in any image in this repo. Sign in at
# runtime with `codex login --device-auth`; the resulting ~/.codex/auth.json
# lives in the home directory, which is exactly what brig persists.
#
# The device-code flow specifically, not plain `codex login`. That one opens a
# listener on the guest's loopback and hands the provider a redirect_uri of
# http://localhost:<port>/callback -- but `localhost` is whichever machine is
# running the *browser*, and that is the host, not the guest. The browser hits
# its own loopback, finds nothing listening, and the login never completes.
# Device auth has no redirect and no listener: the CLI polls the provider
# outbound, which is all a sandboxed guest can do anyway.

# The account the image ends on. `codex` is the answer on a root brig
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
# --build-arg, so the bootable variant stays on `codex` whatever is passed
# here, and `check` asserts that rather than trusting it.
ARG AGENT_HOME=/home/codex
USER ${AGENT_USER}
WORKDIR ${AGENT_HOME}
CMD ["/bin/bash"]
