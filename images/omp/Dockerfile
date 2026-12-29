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

# Oh My Pi (OMP) in a bootable guest image.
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
ARG AGENT_USER=omp
RUN add-agent-user "${AGENT_USER}" "${AGENT_UID}"

# Install the pinned glibc release, checking it against a hash pinned here.
#
# The release publishes SHA256SUMS.txt beside the asset, and checking against
# it was the previous step. That catches a corrupted or truncated download and
# nothing else: the checksum file comes from the same place as the binary, so
# an asset re-uploaded under the same v19.0.1 tag arrives with a
# SHA256SUMS.txt that matches it. These two hashes are the bytes this
# repository reviewed, and a version bump shows them beside the version they
# belong to -- three lines, and no way to ship a build the diff does not show.
#
# Bump all three together, resolving them from the release you mean:
#   curl -fsSL https://github.com/can1357/oh-my-pi/releases/download/v19.0.1/SHA256SUMS.txt
ARG OMP_VERSION=19.0.1
ARG OMP_SHA256_ARM64=237ede0f4994d61f523802c4cf562d4e48bae74c188add792d06d051b907cecf
ARG OMP_SHA256_AMD64=6ceef04430851bb1050c6fda3af467412eb44a11df0a6ff8121fe601013c5415
RUN arch="$(dpkg --print-architecture)" \
 && case "$arch" in \
      arm64) asset=omp-linux-arm64; want="$OMP_SHA256_ARM64" ;; \
      amd64) asset=omp-linux-x64;   want="$OMP_SHA256_AMD64" ;; \
      *) echo "unsupported architecture: $arch" >&2; exit 1 ;; \
    esac \
 && if ! printf '%s\n' "$want" | grep -Eq '^[0-9a-f]{64}$'; then \
      echo "no sha256 pinned for $arch: set OMP_SHA256_ARM64 and OMP_SHA256_AMD64 beside OMP_VERSION" >&2; \
      exit 1; \
    fi \
 && url="https://github.com/can1357/oh-my-pi/releases/download/v${OMP_VERSION}" \
 && mkdir /tmp/omp-release && cd /tmp/omp-release \
 && curl -fsSL -O "$url/$asset" \
 && echo "$want  $asset" | sha256sum -c - \
 && install -m 0755 "$asset" /usr/local/bin/omp \
 && install -d /usr/share/doc/omp \
 && curl -fsSL -o /usr/share/doc/omp/LICENSE "$url/LICENSE" \
 && cd / && rm -rf /tmp/omp-release \
 && omp --version

# No credentials are baked in. OMP writes its state into the runtime home.

# The account the image ends on. `omp` is the answer on a root brig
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
# --build-arg, so the bootable variant stays on `omp` whatever is passed
# here, and `check` asserts that rather than trusting it.
ARG AGENT_HOME=/home/omp
ENV HOME=${AGENT_HOME}
USER ${AGENT_USER}
WORKDIR ${AGENT_HOME}
CMD ["/bin/bash"]
