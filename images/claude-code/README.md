# Claude Code guest image

Claude Code as a bootable guest image: Ubuntu 24.04 (arm64), the `claude` CLI,
and the urunc guest init. Published as `ghcr.io/brig-sh/claude-code:arm64`.

Installed with Anthropic's own install script, then relocated to
`/usr/local/bin/claude`. The in-guest auto-updater is switched off, so the
version baked at build time is the version that runs.

The CLI is a native binary and needs no node, but the guest carries node 22
because skills and plugins do: installing a plugin runs npm, and plenty of
skills shell out to `node` or `npx`.

Beyond the toolchain every image here carries (C, Python, Rust, `gh`), this one
also has Go, the newest stable release at build time from go.dev, in
`/usr/local/go`. `GO_VERSION` takes an exact version to pin it.

brig drops the image's `ENV` and starts the guest with a `PATH` of its own, so
nothing here depends on it: `go` and `gofmt` are linked into `/usr/local/bin`,
and so is every rustup proxy, through a shim that sets `RUSTUP_HOME` and
`CARGO_HOME`. Login shells also get both homes and `/usr/local/cargo/bin` from
`/etc/profile.d/rust.sh`. `check-cli.sh` runs both toolchains with that `PATH`
and nothing else.

The image runs as user `claude` (uid 501 by default), and `/home/claude`
is where brig mounts your persistent home. The CLI lives in
`/usr/local/bin`, outside the home, so that mount cannot shadow it.

501 is the first human user on macOS. On a Linux host it is 1000, so build
with `AGENT_UID=1000` if you want files the agent writes to a bind mount or a
share to come back owned by you:

```bash
make stock AGENT_UID=1000
```

CI publishes that build too, so you do not have to make it yourself:

```bash
docker pull ghcr.io/brig-sh/claude-code-stock:uid1000
```

`:uid1000` is the multi-arch index, with `:arm64-uid1000` and `:amd64-uid1000`
beside it. `:latest` is unchanged and still means the 501 build.

Stock only. The bootable `claude-code` package has no uid tags, because bunny
ignores `--build-arg` and a bootable image built with `AGENT_UID=1000` comes
out on 501 anyway -- healthy-looking and wrong. `make check` asserts the uid
now, so that image fails its own check instead of being published.

The account is `claude` either way. At 1000 it is Ubuntu's own `ubuntu` user
renamed rather than a second account beside it, which is also what puts the
group on 1000 -- at the 501 default the group lands on 1001, because `ubuntu`
is still holding 1000.

**NOFire AI.** Two things come pre-installed, each pinned to a commit in the
Dockerfile:

- The [NOFire AI skills](https://github.com/NOFireAI/skills), as enterprise
  skills in `/etc/claude-code/.claude/skills/`. Claude Code loads them for every
  user, and the folder sits outside the home brig mounts over.
- The [NOFire AI plugin](https://github.com/NOFireAI/claude-code-plugin), which
  brings the NOFire AI MCP server (`https://mcp.nofire.ai/mcp`) and three
  `/nofire:` skills. It is checked out under `/usr/local/share/claude-code` and
  enabled by `/etc/claude-code/managed-settings.json`, which registers it as a
  local marketplace. Claude Code installs it from disk, with no network, on the
  first session. `managed-mcp.json` is avoided on purpose: it would stop users
  from adding MCP servers of their own.

The MCP server only needs sign-in. In `claude`, run `/mcp`, choose
`plugin:nofire:nofire`, then **Authenticate**. The token lives in the home, so
brig keeps it across boots.

**Authentication.** Run `claude` and it walks you through sign-in; the resulting state lives in
the home directory, which brig persists. No credential is baked into the image.

## Build

```bash
make build check
```

`check` asserts the image has a guest kernel, its urunc metadata, both guest
binaries, a `claude` the unprivileged user can run, and Rust and Go that work
without the image's `ENV`.

Tracks the current release: `CLAUDE_VERSION` defaults to `latest`, which the
installer resolves at build time. The in-guest auto-updater is off, so an image
carries the release that was newest when it was built. To pick up a newer one,
run `Build images` on main with `image=claude-code` and `push` on. Its
`claude_version` input takes `latest`, `stable` or an exact version for that
run, and CI runs the result before it reaches the registry.

See the [top-level README](../../README.md) for the knobs, how the two build
stages fit together, and how to verify what we publish.
