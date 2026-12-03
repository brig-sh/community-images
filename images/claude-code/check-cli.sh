# Asserts that the toolchains are there for a guest, not only for docker.
# agent.mk pipes this into the built image as its runtime user, for both the
# bootable and the stock variant, with no network.
#
# brig drops the image's ENV and starts the guest process with a PATH of its
# own and nothing else. docker run hands over that ENV, so its RUSTUP_HOME,
# CARGO_HOME and /usr/local/cargo/bin hide a toolchain a guest cannot reach.
# Everything below runs the way a guest gets it.

set -eu

fail() {
	echo "claude-code toolchain: $*" >&2
	exit 1
}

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

# NOFire AI's skills, where Claude Code reads enterprise skills. The runtime
# user must be able to read every SKILL.md: a root-only file there is a skill
# that silently never loads.
skills=/etc/claude-code/.claude/skills
for s in building-agent-studio-agents checking-deploy-risk-before-merge \
	investigating-production-from-the-ide working-a-nofire-investigation \
	writing-agent-studio-workflows; do
	test -r "$skills/$s/SKILL.md" || fail "NOFire AI skill $s missing or unreadable in $skills"
done
echo "ok: $(ls -d "$skills"/*/ | wc -l | tr -d ' ') NOFire AI skills in $skills"

# The NOFire AI MCP server, through the plugin managed-settings.json enables.
# A fresh home, the way a first boot sees it: the server has to be configured
# with nothing in ~/.claude. Offline, so the health check fails to connect;
# the server being listed at all is what this asserts.
guest 'cd "$HOME" && timeout 60 claude mcp list 2>&1' \
	| grep -q '^plugin:nofire:nofire: https://mcp.nofire.ai/mcp' \
	|| fail "NOFire AI MCP server not configured on a fresh home"
echo "ok: NOFire AI MCP server configured, waiting on sign-in"
