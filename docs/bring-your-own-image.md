# Bring your own image

The images in this repo are a convenience, not a requirement. brig boots an
OCI image and runs a command in it, so any Linux CLI already works without a
template and without asking us to add one.

This page covers the three cases: layering on top of one of our images,
building a guest image from scratch, and running a plain container image.

## Layering on one of ours

The quickest path. Our images carry TLS roots, curl, git, a few networking
tools, the agent CLI, node for the agents' own skills and plugins, a C
toolchain, python3 with venv and pip, Rust with clippy and rustfmt, Go, `gh`,
and passwordless `sudo` for the agent user. All of that except the CLI comes
from `agent-base`.

That last part matters more than it sounds. The agent can `apt-get install`
whatever a task turns out to need, at runtime, without a derived image at all:

```console
$ sudo apt-get update && sudo apt-get install -y libpq-dev
```

So reach for a derived image when you want something baked in -- pinned, and
there on every boot rather than re-installed each session:

```dockerfile
FROM ghcr.io/brig-sh/claude-code-stock:root

RUN apt-get update && apt-get install -y --no-install-recommends \
    openjdk-21-jdk-headless postgresql-client \
 && rm -rf /var/lib/apt/lists/*
```

`<agent>-stock:root` is the package CI keeps up to date. It is a plain OCI
image that runs as root, and brig boots it the same way as the plain images
below, with an external kernel. The bootable `<agent>` package is no longer
updated. To layer on a bootable image, build it locally with `make -C
images/claude-code build` and start `FROM` the tag it prints.

Two things to keep in mind.

Install outside the agent's home (`/root` here, `/home/<agent>` on the other
variants). A host directory gets mounted over it at boot, so anything you put
there at build time disappears the moment the guest starts. This is also why
our own Dockerfiles relocate the agent binary to `/usr/local/bin`.

On a bootable image, do not touch `/.boot/kernel`, `/urunc.json`, `/urunit`
or `/urunit-agent`. That is the bootable part, and it is inherited from the
base for free.

## Building a guest image from scratch

For an agent we do not ship, copy the closest `images/<agent>/` directory and
replace the install stanza. Start from `ghcr.io/brig-sh/agent-base`, the image
every agent here is built on. It has the toolchains and the `add-agent-user`
helper, which creates the account with the uid handling brig needs. The
skeleton is:

```dockerfile
#syntax=harbor.nbfc.io/nubificus/bunny:latest@sha256:f4e9d86375f6975600d3c569a717ee9c6b2d9d5f607ad1d4a49daa05d8cf3893

FROM ghcr.io/brig-sh/agent-base:latest

ARG AGENT_UID=501
RUN add-agent-user myagent ${AGENT_UID}

# ... install the CLI into /usr/local/bin, then run it once with --version
# so a broken install fails the build rather than the boot ...

USER myagent
WORKDIR /home/myagent
CMD ["/bin/bash"]
```

Pin the base by digest for a reproducible build:
`crane digest ghcr.io/brig-sh/agent-base:latest`. Use `FROM ubuntu:24.04`
instead if you want none of our toolchains; you then create the account
yourself.

The `#syntax` line is what makes this bootable. It swaps in
[bunny](https://github.com/nubificus/bunny) as the BuildKit frontend, which
adds a guest kernel under `/.boot` and the urunc metadata in `/urunc.json`.

Note the digest. A frontend is not a base image you inspect afterwards -- it
is the program that decides what your image contains, so `:latest` on its own
means your build output is whatever that tag pointed at on the day you ran it.
Ours are pinned the same way. Resolve a current digest with
`crane digest harbor.nbfc.io/nubificus/bunny:latest` and bump it when you mean
to.

Then overlay the guest init on top, which is what `Dockerfile.overlay` and
`images/agent.mk` do for you:

```bash
make -C images/myagent build check
```

`check` is worth running. It asserts the image has a kernel, its urunc
metadata, both guest binaries, and a CLI the unprivileged user can actually
run. Those are exactly the four ways an image looks fine and then fails at
boot.

## Running a plain container image

You do not need bunny at all. Drop the `#syntax` line and you have an ordinary
OCI image, which brig can boot with an external kernel rather than a bundled
one.

This is the right shape when you already have an image you trust -- a
company base image, or one of the vendors' own published images -- and you
just want an agent inside it. Add the CLI, keep everything else.

## What makes a good agent image

A few things we learned building the ones here.

**Pin the CLI version.** Piping a vendor install script that resolves to
"latest" means two builds a week apart give you two different agents, and you
find out at the worst possible moment. Every Dockerfile here takes an `ARG`
with an exact version.

**Run the CLI once at build time.** A `--version` at the end of the install
layer costs nothing and turns a silent bad install into a failed build.

**Do not bake credentials.** Not a key, not a token, not a session file. The
agent authenticates at runtime and its state lives in the home directory,
which is the part that gets persisted. An image with a key in it is an image
you cannot share, and the whole point here is images you can share.

**Check the install path is readable by the runtime user.** npm and pip
install as root; the guest does not run as root. A `chmod -R a+rX` over the
install tree is usually all it takes. Our node-based images (`gemini`, `grok`)
do exactly this.

**Keep it small.** Every megabyte is a megabyte the guest pages in at boot.
`--no-install-recommends` and a `rm -rf /var/lib/apt/lists/*` in the same
layer are the easy wins.

## Getting it added here

If you build an image for an agent we do not ship, we would like it. Open a
pull request -- see [CONTRIBUTING.md](../CONTRIBUTING.md). The bar is that it
builds, `make check` passes, and the CLI is pinned.
