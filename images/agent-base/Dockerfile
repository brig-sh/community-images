# The base every agent image in this repo builds on: TLS roots, a fetcher,
# git, enough networking tooling to diagnose a guest from inside it, and the
# toolchains an agent reaches for (cc, python3, Rust, Go, node, gh).
#
# A plain OCI image with no #syntax line. bunny only runs at the agent layer:
# images/<agent>/Dockerfile starts FROM this image, and bunny adds the guest
# kernel and the urunc metadata there. Nothing here is specific to an agent or
# to an account. The agent image creates its own user (see add-agent-user) and
# installs its CLI on top.
#
# Published as ghcr.io/brig-sh/agent-base, one tag per arch plus a :latest
# index. It is also the base to start from for your own image; see
# docs/bring-your-own-image.md.
#
# No platform pin on the FROM, so the build follows --platform and one
# Dockerfile serves arm64 and amd64.
FROM ubuntu:24.04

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
#
# The ENV serves docker and Kubernetes, never a guest. brig starts the guest
# process with an environment of its own, PATH=/usr/local/sbin:/usr/local/bin:
# /usr/sbin:/usr/bin:/sbin:/bin and no RUSTUP_HOME, so the guest finds no cargo
# and rustup looks for its toolchains in ~/.rustup. Every rustup proxy is linked
# into /usr/local/bin as well, through a shim that sets both homes and hands
# over to the proxy. /etc/profile.d/rust.sh exports the same for login shells
# and adds /usr/local/cargo/bin, where `cargo install` puts what it builds, to
# their PATH.
ENV RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    PATH=/usr/local/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
RUN curl -fsSL https://sh.rustup.rs \
      | sh -s -- -y --no-modify-path --profile minimal -c clippy -c rustfmt \
 && chmod -R a+rwX /usr/local/rustup /usr/local/cargo \
 && mkdir -p /usr/local/libexec \
 && printf '%s\n' '#!/bin/sh' \
      ': "${RUSTUP_HOME:=/usr/local/rustup}" "${CARGO_HOME:=/usr/local/cargo}"' \
      'export RUSTUP_HOME CARGO_HOME' \
      'exec "/usr/local/cargo/bin/${0##*/}" "$@"' \
      > /usr/local/libexec/rustup-env \
 && chmod 0755 /usr/local/libexec/rustup-env \
 && for p in /usr/local/cargo/bin/*; do \
      ln -s ../libexec/rustup-env "/usr/local/bin/${p##*/}"; \
    done \
 && printf '%s\n' \
      ': "${RUSTUP_HOME:=/usr/local/rustup}" "${CARGO_HOME:=/usr/local/cargo}"' \
      'export RUSTUP_HOME CARGO_HOME' \
      'case ":$PATH:" in *:/usr/local/cargo/bin:*) ;; *) PATH="/usr/local/cargo/bin:$PATH" ;; esac' \
      > /etc/profile.d/rust.sh \
 && rustc --version && cargo --version && cargo clippy --version \
 && env -i PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
      sh -c 'cargo clippy --version && rustup show active-toolchain'

# Go, from go.dev's own release tarball into /usr/local/go, with go and gofmt
# linked into /usr/local/bin. The go command finds its root from its own path,
# so it needs none of the ENV brig drops. GOPATH and the build cache stay at
# their defaults, ~/go and ~/.cache, in the home brig persists: modules fetched
# in one session are there in the next.
#
# "latest" takes the newest stable release at build time; pass an exact version
# (1.27.4) to pin. The sha256 comes from go.dev's release index, fetched over
# the same TLS as the tarball, and the build fails when it does not match.
ARG GO_VERSION=latest
RUN arch="$(dpkg --print-architecture)" \
 && index="$(curl -fsSL 'https://go.dev/dl/?mode=json&include=all')" \
 && if [ "${GO_VERSION}" = latest ]; then \
      v="$(printf '%s' "$index" | jq -r '[.[] | select(.stable)][0].version')"; \
    else \
      v="go${GO_VERSION#go}"; \
    fi \
 && sha="$(printf '%s' "$index" | jq -r --arg v "$v" --arg a "$arch" \
      '.[] | select(.version == $v) | .files[] | select(.os == "linux" and .arch == $a and .kind == "archive") | .sha256')" \
 && [ -n "$sha" ] || { echo "go.dev lists no linux-$arch archive for $v" >&2; exit 1; } \
 && curl -fsSL -o /tmp/go.tar.gz "https://go.dev/dl/$v.linux-$arch.tar.gz" \
 && echo "$sha  /tmp/go.tar.gz" | sha256sum -c - \
 && tar -C /usr/local -xzf /tmp/go.tar.gz \
 && rm /tmp/go.tar.gz \
 && ln -s ../go/bin/go ../go/bin/gofmt /usr/local/bin/ \
 && env -i PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin go version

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

# Creates the agent's account, /work and the passwordless sudoers drop-in.
# One copy of the uid handling for every image; the script has the details.
COPY add-agent-user /usr/local/sbin/add-agent-user
RUN chmod 0755 /usr/local/sbin/add-agent-user

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TERM=xterm-256color

CMD ["/bin/bash"]
