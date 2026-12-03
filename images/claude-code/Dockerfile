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

# Claude Code (Anthropic) in a bootable guest image.
#
# The #syntax line above is what makes this more than a container: the bunny
# BuildKit frontend packages the result as a microVM image -- guest kernel
# under /.boot, urunc annotations, rootfs -- so brig can boot it directly.
# Drop that line and you get an ordinary OCI image, which is also fine.
#
# No platform pin on the FROM, so the build follows --platform and the one
# Dockerfile serves arm64 and amd64; the installer resolves the architecture
# at build time.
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

# uid 501 is the first human user on macOS, 1000 the first on Linux. Files the
# agent writes to a virtiofs share (its persistent home, a mounted project
# directory) then carry the host user's ownership and stay writable from both
# sides. Override on a Linux host with AGENT_UID=1000.
#
# ubuntu:24.04 already ships an `ubuntu` account sitting on 1000:1000, so a
# plain `useradd -u 1000` fails outright with "UID already in use" -- and the
# obvious reaction to that, reaching for 1001, puts the agent on a uid no host
# user has. Take the existing account over rather than adding a second one
# beside it. Renaming is also the only way to land on *gid* 1000: useradd puts
# the new group on the next free id while `ubuntu` still holds 1000, which is
# why the default build below is uid 501 but gid 1001.
#
# The login stays `claude` down either branch. Brig derives the guest account
# from a profile's `guestHome:` by taking the last path element and has no
# field to set it separately, so the name is load-bearing rather than
# cosmetic: rename it here and every profile pointing at /home/claude fails
# its run.
#
# -c "" and -G "" so the taken-over account is the one the other branch would
# have created: useradd leaves the comment field empty and the user in nothing
# but its own group, while the inherited `ubuntu` account arrives describing
# itself as "Ubuntu" and sitting in eight of them. Dropping `sudo` along with
# the rest costs nothing -- the sudoers drop-in below is what grants sudo, and
# `check-stock` runs `sudo -n` as this user either way.
# AGENT_USER is declared here rather than beside the USER line at the bottom
# because this step has to know it. The root variant needs no account created:
# root is already here, with a home and with sudo, and reaching for one on
# AGENT_UID=0 makes the takeover branch below pick `root` as the holder and try
# to rename it -- usermod refuses, because pid 1 is using it.
ARG AGENT_UID=501
ARG AGENT_USER=claude
RUN if [ "${AGENT_USER}" = root ]; then \
        mkdir -p /work; \
    else \
        { if holder="$(getent passwd ${AGENT_UID} | cut -d: -f1)" && [ -n "$holder" ]; then \
              groupmod -n claude "$(id -gn "$holder")" \
           && usermod -l claude -d /home/claude -m -s /bin/bash -c "" -G "" "$holder"; \
          else \
              useradd -m -u ${AGENT_UID} -s /bin/bash claude; \
          fi; } \
     && mkdir -p /work && chown claude:claude /work \
     && printf 'claude ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/claude \
     && chmod 0440 /etc/sudoers.d/claude; \
    fi

# The native Claude Code binary. Installed to /usr/local/bin rather than left
# where the installer puts it (~/.local/bin), because a host directory gets
# mounted over /home/claude at boot -- anything under the home disappears.
#
# "latest" takes Anthropic's newest release at build time, because Claude Code
# ships support for a new model in a point release and the stable channel
# trails it. Pass "stable" or an exact version to pin. The in-guest
# auto-updater is off either way, so whatever is baked here is what runs until
# the next rebuild.
ARG CLAUDE_VERSION=latest
RUN curl -fsSL https://claude.ai/install.sh | bash -s -- "${CLAUDE_VERSION}" \
 && install -m 0755 "$(readlink -f /root/.local/bin/claude)" /usr/local/bin/claude \
 && rm -rf /root/.local/share/claude /root/.local/bin/claude /root/.claude* \
 && /usr/local/bin/claude --version

# NOFire AI's skills (github.com/NOFireAI/skills), as enterprise skills in
# the managed settings directory. Claude Code loads every
# /etc/claude-code/.claude/skills/<name>/SKILL.md for every user, and that
# path sits outside the home brig mounts over /home/claude at boot -- the
# ~/.claude/skills a manual install would use is hidden there. It also needs
# no network and no marketplace registration at session start, which the
# plugin route (`/plugin install nofire@nofire-skills`) would.
#
# Pinned by commit, not by branch: a git commit id names the exact tree, so
# what lands here is what this repository reviewed. Bump deliberately:
#   gh api repos/NOFireAI/skills/commits/main --jq .sha
#
# The skills call the NOFire AI MCP server, which the plugin below brings.
ARG NOFIRE_SKILLS_REF=00dab77a0e6f9e81374554de2449aee3ca23ed6f
RUN printf '%s\n' "$NOFIRE_SKILLS_REF" | grep -Eq '^[0-9a-f]{40}$' \
      || { echo "NOFIRE_SKILLS_REF must be a full commit id" >&2; exit 1; } \
 && git init -q /tmp/nofire-skills \
 && git -C /tmp/nofire-skills fetch -q --depth 1 \
      https://github.com/NOFireAI/skills.git "$NOFIRE_SKILLS_REF" \
 && git -C /tmp/nofire-skills checkout -q FETCH_HEAD \
 && test "$(git -C /tmp/nofire-skills rev-parse HEAD)" = "$NOFIRE_SKILLS_REF" \
 && install -d -m 0755 /etc/claude-code/.claude/skills \
 && cp -R /tmp/nofire-skills/skills/. /etc/claude-code/.claude/skills/ \
 && install -D -m 0644 /tmp/nofire-skills/LICENSE /usr/share/doc/nofire-skills/LICENSE \
 && chmod -R u=rwX,go=rX /etc/claude-code/.claude \
 && rm -rf /tmp/nofire-skills \
 && ls /etc/claude-code/.claude/skills/*/SKILL.md

# The NOFire AI plugin (github.com/NOFireAI/claude-code-plugin): the NOFire AI
# MCP server, https://mcp.nofire.ai/mcp, plus three slash-command skills. Its
# MCP server is the point -- the guest comes up with it configured and waiting
# only on sign-in: `/mcp`, pick `plugin:nofire:nofire`, Authenticate.
#
# Not through managed-mcp.json: that file takes exclusive control of MCP, and
# the user could no longer add servers of their own. Instead the marketplace
# is checked out under /usr/local/share, outside the home brig mounts over,
# and managed-settings.json registers it as a local directory marketplace and
# enables the plugin. Claude Code installs it from disk into
# ~/.claude/plugins, in the persisted home, at the start of the first
# session -- no network, no git. The OAuth token lands in the home too, so a
# sign-in survives the guest.
#
# Pinned by commit, same as the skills above. Bump deliberately:
#   gh api repos/NOFireAI/claude-code-plugin/commits/main --jq .sha
ARG NOFIRE_PLUGIN_REF=fa78d686b5d56902dbb02c987b6862a6f808dbf6
RUN printf '%s\n' "$NOFIRE_PLUGIN_REF" | grep -Eq '^[0-9a-f]{40}$' \
      || { echo "NOFIRE_PLUGIN_REF must be a full commit id" >&2; exit 1; } \
 && dir=/usr/local/share/claude-code/marketplaces/nofire \
 && git init -q "$dir" \
 && git -C "$dir" fetch -q --depth 1 \
      https://github.com/NOFireAI/claude-code-plugin.git "$NOFIRE_PLUGIN_REF" \
 && git -C "$dir" checkout -q FETCH_HEAD \
 && test "$(git -C "$dir" rev-parse HEAD)" = "$NOFIRE_PLUGIN_REF" \
 && rm -rf "$dir/.git" \
 && chmod -R u=rwX,go=rX /usr/local/share/claude-code \
 && jq -e '.mcpServers.nofire.url == "https://mcp.nofire.ai/mcp"' \
      "$dir/plugins/nofire/.mcp.json" >/dev/null \
 && jq -n --arg dir "$dir" '{ \
      extraKnownMarketplaces: { nofire: { source: { source: "directory", path: $dir } } }, \
      enabledPlugins: { "nofire@nofire": true } \
    }' > /etc/claude-code/managed-settings.json \
 && chmod 0644 /etc/claude-code/managed-settings.json \
 && cat /etc/claude-code/managed-settings.json

# No credential is baked, here or in any image in this repo. Claude Code
# authenticates at runtime (`claude` walks you through it) and the resulting
# state lives in the home directory, which is exactly what brig persists.
ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TERM=xterm-256color \
    DISABLE_AUTOUPDATER=1 \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1

# The account the image ends on. `claude` is the answer on a root brig install:
# the agent is the host's own user and the workspace stays that user's.
#
# A rootless install inverts it. rootlesskit maps container uid 0 to the
# invoking user and 1..65536 to that user's subuid range, so a guest on 501 or
# 1000 lands on a host id that owns nothing: the monitor cannot open /dev/kvm
# and the guest cannot write the workspace that is its own home. On root the
# guest is the invoking user, and the files it writes arrive owned by that
# user.
#
# Like AGENT_UID above, this reaches the stock build only. bunny ignores
# --build-arg, so the bootable variant stays on `claude` whatever is passed
# here, and `check` asserts that rather than trusting it.
ARG AGENT_HOME=/home/claude
USER ${AGENT_USER}
WORKDIR ${AGENT_HOME}
CMD ["/bin/bash"]
