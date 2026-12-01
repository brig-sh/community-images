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
FROM ubuntu:24.04

# The shared base every agent image in this repo starts from: TLS roots, a
# fetcher, git, enough networking tooling to diagnose the guest from inside
# it, and a working toolchain.
#
# The toolchain is not decoration. An agent asked to fix a bug will try to
# build and test the thing it just edited, and a guest with no cc(1) fails at
# that point with an error about the project rather than about the image.
# python3 with venv and pip for the same reason.
#
# sudo is passwordless for the agent user, so it can apt-get install whatever
# the task turns out to need. That is not a hole in the sandbox: the boundary
# here is the VM, not the user account inside it, and an agent that cannot
# install a missing header is an agent that stops halfway through the job. The
# stock container variant inherits this too, which is worth knowing if you run
# it somewhere the container boundary *is* your boundary.
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl wget git bash procps less file jq unzip \
    net-tools iproute2 iputils-ping dnsutils \
    sudo build-essential pkg-config python3 python3-venv python3-pip \
 && rm -rf /var/lib/apt/lists/*

# The GitHub CLI, from GitHub's own signed apt repo rather than a release
# tarball, so apt keeps it current alongside everything else. The keyring is
# fetched fail-closed (a bad download aborts the layer), and the repo's arch
# comes from dpkg so one line resolves on both arm64 and amd64.
RUN install -m 0755 -d /usr/share/keyrings \
 && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
      -o /usr/share/keyrings/githubcli-archive-keyring.gpg \
 && chmod 0644 /usr/share/keyrings/githubcli-archive-keyring.gpg \
 && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      > /etc/apt/sources.list.d/github-cli.list \
 && apt-get update && apt-get install -y --no-install-recommends gh \
 && rm -rf /var/lib/apt/lists/* \
 && gh --version

# Rust, via rustup, under /usr/local rather than a home directory -- a host
# directory is mounted over the agent's home at boot and would hide it.
#
# The minimal profile plus clippy and rustfmt: an agent writing Rust reaches
# for `cargo clippy` and `cargo fmt` immediately, while the offline docs the
# default profile installs are dead weight in a sandbox.
#
# a+rwX, not a+rX, because the agent runs unprivileged and rustup writes into
# these trees whenever it adds a target or a component.
ENV RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    PATH=/usr/local/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
RUN curl -fsSL https://sh.rustup.rs \
      | sh -s -- -y --no-modify-path --profile minimal -c clippy -c rustfmt \
 && chmod -R a+rwX /usr/local/rustup /usr/local/cargo \
 && rustc --version && cargo --version && cargo clippy --version

# node, for the agent's own extensions rather than for the CLI itself. Skills
# and plugins routinely shell out to node or npx -- installing a Claude Code
# plugin runs npm behind the scenes -- and a guest without them fails at the
# point of use, with an error that names the skill rather than the image.
# NodeSource, because Ubuntu 24.04 ships node 18.
ARG NODE_MAJOR=22
RUN curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash - \
 && apt-get install -y --no-install-recommends nodejs \
 && rm -rf /var/lib/apt/lists/* \
 && node --version && npx --version

# uid 501 is the first human user on macOS. Files the agent writes to a
# virtiofs share (its persistent home, a mounted project directory) then
# carry the host user's ownership and stay writable from both sides.
# AGENT_USER is declared here rather than beside the USER line at the bottom
# because this step has to know it. The root variant needs no account
# created: root is already here, with a home and with sudo, and
# `useradd -u 0` fails outright with "UID 0 is not unique".
ARG AGENT_UID=501
ARG AGENT_USER=omp
RUN if [ "${AGENT_USER}" = root ]; then \
        mkdir -p /work; \
    else \
        useradd -m -u ${AGENT_UID} -s /bin/bash omp \
     && mkdir -p /work && chown omp:omp /work \
     && printf 'omp ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/omp \
     && chmod 0440 /etc/sudoers.d/omp; \
    fi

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
ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TERM=xterm-256color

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
