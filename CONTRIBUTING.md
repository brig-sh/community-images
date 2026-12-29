# Contributing

Adding an agent should be a copy and an edit. If it turns into anything more
than that, the build tooling is wrong and we would rather hear about it.

## Adding an agent image

1. Copy the closest existing directory. `codex` and `opencode` install a
   native binary from a release tarball, `gemini` and `grok` go through npm
   and carry a node runtime, `claude-code` uses a vendor install script.
   Start from whichever matches how your agent ships.

   ```bash
   cp -r images/codex images/myagent
   ```

   `images/codex/check-cli.sh` checks the layout of the codex package, and
   `make check` runs any `check-cli.sh` it finds. Delete it from the copy, or
   rewrite it for your agent.

2. Edit `images/myagent/Makefile` -- it is four lines. `AGENT` is the
   directory and image name, `CLI` is the binary `make check` looks for.

3. Edit `images/myagent/Dockerfile`. It starts `FROM ${AGENT_BASE}`, which
   brings the toolchains and the `add-agent-user` helper. Change the
   `AGENT_USER` default, the install stanza, and the header comment. Take
   the CLI version from an `ARG` (see below for its default), and run it
   once with `--version` at the end of the install layer.

4. Edit `images/myagent/Dockerfile.overlay` -- only the `LABEL` block, to name
   the agent.

5. Add `myagent` to the two lists in
   `.github/workflows/build-images.yml`: the `filters` block in the `select`
   job, and the `image` dispatch choices. If it should publish automatically,
   add it to `PUBLISHABLE` too.

6. Build it and check it:

   ```bash
   make -C images/myagent build check
   ```

Open the pull request once `check` passes. CI builds the stock image again
on a clean runner, on the image's own account and on root, which catches the
things that only work because of something on your machine. CI runs the bunny
build only on a dispatch with `bootable` set, so your `make build check` is
the one that covers the bootable image.

## What we look for in review

Nothing exotic, but these come up:

- The CLI version comes from an `ARG`. It defaults to `latest` for an agent
  that gains new models and fixes through its own point releases (Claude Code,
  codex, gemini, grok, opencode), and to an exact version otherwise (cursor).
  The herdr image installs Claude Code on `latest` and pins herdr exactly, by
  version and sha256, since herdr signs nothing.
- The agent binary is installed outside `/home`. A host directory is mounted
  over the home at boot, so anything under there is gone at runtime.
- No credential of any kind is baked into the image.
- The install tree is readable by the unprivileged user. npm and pip install
  as root; the guest does not run as root.
- `--no-install-recommends`, and the apt lists cleaned in the same layer.
- Nothing the other agents would also want goes into an agent's Dockerfile.
  A toolchain or a tool every agent can use goes into `images/agent-base`, so
  every image gets it. An agent's Dockerfile holds its account, its CLI and
  what only that CLI needs (eg. sshd for herdr).

## The shared base

`images/agent-base` holds what every agent image has in common: the apt
toolchain, `gh`, Rust, Go, node, the locale, and `add-agent-user`, which
creates the agent's account with the uid handling in one place. It is a plain
OCI image. bunny only runs at the agent layer.

`make build` in an agent directory rebuilds the base first, so an agent image
is always built on the base from the same commit. `make check` asserts that
the agent image sits on the layers of that local base. bunny ignores
`--build-arg`, so it cannot be told which base to use, and it pulls the
published one when the local tag is missing.

A change to `images/agent-base` rebuilds every agent image on a push to main.
A pull request that also touches an agent directory builds the base and that
agent only, the same narrowing that applies to `agent.mk` and the workflow.

## Bumping a version

An image on `latest` takes a newer release when it is rebuilt: run
`Build images` on main with the image and `push` on. The Claude images also
take `claude_version` there, to pick `stable` or an exact version for that
run. An image pinned to an exact version is bumped by changing its `ARG` in a
pull request. Either way CI builds it and `make check` runs the new CLI, so a
broken release fails before it reaches the registry.

Bumps are deliberate rather than automated. Nothing rebuilds on a schedule: an
image changes when a build runs, from a dispatch or from a push to main that
touches it.

## Commits

Conventional Commits, capitalized imperative after the colon:

```
feat(gemini): Bump the CLI to 0.56.0
fix(grok): Make the unpacked launcher readable by the runtime user
```

Sign off your commits (`git commit -s`).

## Reporting a broken image

Open an issue with the image reference, the digest (`crane digest <ref>`) and
what failed. If it is a boot failure rather than a build failure, the guest
console output is the useful part.

Support is not exhaustive and we do not claim it is. If an image here breaks,
we want to know. If an agent we do not ship does not work, that is a
bring-your-own-image question -- see
[docs/bring-your-own-image.md](docs/bring-your-own-image.md).

## AI policy

AI-assisted development is welcome in community-images. See [AI_POLICY.md](AI_POLICY.md).
