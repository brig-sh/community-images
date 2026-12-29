# Asserts that the toolchains agent-base installs are usable by the image's
# runtime user. The agent-base Makefile runs it against the base, and agent.mk
# runs it against every agent image, bootable and stock. It is piped into the
# image, runs under /bin/sh as the image's own user, and has no network.
#
# As the runtime user, because that is who the agent is: a toolchain only root
# can reach is no toolchain. `sudo -n` proves the agent can install packages
# without being prompted for a password it does not have.

set -eu

fail() {
	echo "toolchain: $*" >&2
	exit 1
}

for c in cc make python3 gh cargo node npx; do
	command -v "$c" >/dev/null || fail "no $c on the runtime user PATH"
done
cargo clippy --version >/dev/null 2>&1 || fail "clippy missing"
cargo fmt --version >/dev/null 2>&1 || fail "rustfmt missing"
sudo -n true 2>/dev/null || fail "$(id -un) cannot sudo without a password"
echo "ok: $(cc --version | head -1), $(python3 --version), $(rustc --version), $(gh --version | head -1), node $(node --version), passwordless sudo"

# rustup writes into /usr/local/{rustup,cargo} whenever the agent adds a target
# or a component, so the runtime user needs write access there.
test -w /usr/local/cargo -a -w /usr/local/rustup \
	|| fail "$(id -un) cannot write the rust toolchain dirs"
echo "ok: rust toolchain writable by $(id -un)"

# brig drops the image's ENV and starts the guest process with a PATH of its
# own and nothing else. docker run hands over that ENV, so its RUSTUP_HOME,
# CARGO_HOME and /usr/local/cargo/bin hide a toolchain a guest cannot reach.
# Everything below runs the way a guest gets it.

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

guest() {
	env -i PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
		HOME="$work" /bin/sh -c "$1"
}

guest 'cargo clippy --version && cargo fmt --version' >/dev/null 2>&1 \
	|| fail "no cargo, clippy or rustfmt on the PATH brig gives the guest"
guest 'rustup show active-toolchain' >/dev/null 2>&1 \
	|| fail "rustup finds no toolchain without RUSTUP_HOME"
echo "ok: $(guest 'rustc --version') without the image ENV"

# A program that builds and runs: the go command finds its root from its own
# path, and GOCACHE and GOPATH land in the home.
guest 'mkdir -p "$HOME/hello" && cd "$HOME/hello" \
	&& printf "package main\n\nimport \"fmt\"\n\nfunc main() { fmt.Println(\"ok\") }\n" > main.go \
	&& go mod init hello >/dev/null 2>&1 \
	&& test "$(go run .)" = ok \
	&& test -z "$(gofmt -l .)"' \
	|| fail "go cannot build a program on the PATH brig gives the guest"
echo "ok: $(guest 'go version') builds offline without the image ENV"
