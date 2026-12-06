#!/usr/bin/env bash
# Installs apple-notes-reminders-mcp and registers it with Claude Desktop.
#
# Reading the Notes database needs Full Disk Access, and macOS checks that grant
# against the node binary running the server (Claude launches MCP servers as
# their own responsible process). So rather than granting it to your shared
# node, which every npm/npx script would then inherit, this downloads the
# official Node.js build matching your node's version (same native-module ABI),
# verifies its checksum and signature, and installs it as a private binary used
# only by this server. Pass --use-system-node to skip that and use node on PATH.
set -euo pipefail

USE_SYSTEM_NODE=0
for arg in "$@"; do
  case "$arg" in
    --use-system-node) USE_SYSTEM_NODE=1 ;;
    *) echo "error: unknown option '$arg'" >&2; exit 1 ;;
  esac
done

SERVER_NAME="apple-notes-reminders"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$HOME/Library/Application Support/Claude"
CONFIG_FILE="$CONFIG_DIR/claude_desktop_config.json"
# Named distinctly (not "node") so its Full Disk Access row in System Settings,
# which shows only the file name, can't be mistaken for a shared node.
PRIVATE_NODE="$HOME/.apple-notes-reminders-mcp/bin/apple-notes-mcp-node"
LEGACY_PRIVATE_NODE="$HOME/.apple-notes-reminders-mcp/bin/node"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: this server is macOS-only" >&2
  exit 1
fi

if ! command -v node >/dev/null 2>&1; then
  echo "error: node not found on PATH — install Node.js 18+ first" >&2
  exit 1
fi

NODE_MAJOR="$(node -e 'console.log(process.versions.node.split(".")[0])')"
if (( NODE_MAJOR < 18 )); then
  echo "error: Node.js 18+ required, found $(node -v)" >&2
  exit 1
fi

echo "==> Installing dependencies (also builds swift/reminders-daemon via postinstall)"
(cd "$REPO_DIR" && npm install)

echo "==> Building TypeScript"
(cd "$REPO_DIR" && npm run build)

if [[ ! -x "$REPO_DIR/swift/reminders-daemon" ]]; then
  echo "error: swift/reminders-daemon was not built — check npm install output above" >&2
  exit 1
fi

if (( USE_SYSTEM_NODE )); then
  NODE_BIN="$(command -v node)"
  case "$NODE_BIN" in
    *"/.nvm/"*|*"/.asdf/"*|*"/.volta/"*|*"/fnm/"*)
      echo "warning: '$NODE_BIN' is a version-manager path and may break when you"
      echo "         switch Node versions."
      ;;
  esac
else
  NODE_VERSION="$(node -p 'process.version')"
  case "$(uname -m)" in
    arm64) NODE_ARCH=arm64 ;;
    x86_64) NODE_ARCH=x64 ;;
    *) echo "error: unsupported architecture $(uname -m)" >&2; exit 1 ;;
  esac
  if [[ -x "$PRIVATE_NODE" && "$("$PRIVATE_NODE" -p 'process.version')" == "$NODE_VERSION" ]]; then
    echo "==> Private node $NODE_VERSION already installed at $PRIVATE_NODE"
  else
    TARBALL="node-$NODE_VERSION-darwin-$NODE_ARCH.tar.gz"
    BASE_URL="https://nodejs.org/dist/$NODE_VERSION"
    echo "==> Downloading official $TARBALL for this server's private node"
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT
    curl -fsSL "$BASE_URL/$TARBALL" -o "$WORK/$TARBALL"
    curl -fsSL "$BASE_URL/SHASUMS256.txt" -o "$WORK/SHASUMS256.txt"
    (cd "$WORK" && grep " $TARBALL\$" SHASUMS256.txt | shasum -a 256 -c - >/dev/null) \
      || { echo "error: checksum mismatch for $TARBALL" >&2; exit 1; }
    tar -xzf "$WORK/$TARBALL" -C "$WORK" "node-$NODE_VERSION-darwin-$NODE_ARCH/bin/node"
    EXTRACTED="$WORK/node-$NODE_VERSION-darwin-$NODE_ARCH/bin/node"
    codesign --verify --strict "$EXTRACTED" \
      || { echo "error: $TARBALL's node binary failed signature verification" >&2; exit 1; }
    mkdir -p "$(dirname "$PRIVATE_NODE")"
    install -m 755 "$EXTRACTED" "$PRIVATE_NODE"
    echo "    installed $PRIVATE_NODE"
    echo "    (if you had granted Full Disk Access to an older copy, re-add it below)"
  fi
  if [[ -e "$LEGACY_PRIVATE_NODE" ]]; then
    rm -f "$LEGACY_PRIVATE_NODE"
    echo "    removed old private binary $LEGACY_PRIVATE_NODE (re-grant Full Disk Access to the new path below)"
  fi
  NODE_BIN="$PRIVATE_NODE"
fi

echo "==> Registering '$SERVER_NAME' in Claude Desktop config"
mkdir -p "$CONFIG_DIR"
if [[ -f "$CONFIG_FILE" ]]; then
  BACKUP="$CONFIG_FILE.bak.$(date +%Y%m%d-%H%M%S)"
  cp "$CONFIG_FILE" "$BACKUP"
  echo "    backed up existing config to $BACKUP"
fi

CONFIG_FILE="$CONFIG_FILE" SERVER_NAME="$SERVER_NAME" NODE_BIN="$NODE_BIN" REPO_DIR="$REPO_DIR" \
  node --input-type=module <<'EOF'
import fs from "node:fs";

const configFile = process.env.CONFIG_FILE;
const serverName = process.env.SERVER_NAME;
const nodeBin = process.env.NODE_BIN;
const repoDir = process.env.REPO_DIR;

let config = {};
if (fs.existsSync(configFile)) {
  const raw = fs.readFileSync(configFile, "utf8").trim();
  config = raw ? JSON.parse(raw) : {};
}

config.mcpServers = config.mcpServers || {};
config.mcpServers[serverName] = {
  command: nodeBin,
  args: [`${repoDir}/dist/index.js`],
};

fs.writeFileSync(configFile, JSON.stringify(config, null, 2) + "\n");
console.log(`    wrote ${configFile}`);
EOF

NODE_REAL="$(realpath "$NODE_BIN" 2>/dev/null || echo "$NODE_BIN")"

cat <<MSG

==> Done.

Before it works, macOS needs two permissions:
  - Automation permission for Claude Desktop to control Notes.app and
    Reminders.app (prompted automatically on first use, or set in
    System Settings -> Privacy & Security -> Automation)
  - Full Disk Access for the Node.js binary, to read the Notes database:
      $NODE_REAL
    (System Settings -> Privacy & Security -> Full Disk Access -> +,
    then Cmd+Shift+G and paste the path above). Granting it to Claude
    alone is not enough: Claude launches MCP servers as their own
    responsible process, so macOS checks node itself. Whatever runs on
    that binary gets the access, which is why the default install uses
    a private copy only this server runs.

Then quit and reopen Claude Desktop so it picks up the new MCP server.
MSG