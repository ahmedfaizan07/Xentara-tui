#!/usr/bin/env bash
# -- Xentara MCP: Claude Desktop setup for macOS --------------------------------
# One-time setup for connecting Claude Desktop (macOS) to a remote Xentara MCP
# HTTP server, via the mcp-remote bridge. The macOS counterpart of
# setup-windows-client.ps1. Run on the Mac, e.g.:
#
#   curl -fsSL https://raw.githubusercontent.com/ahmedfaizan07/Xentara-tui/main/mcp-server/setup-macos-client.sh \
#     | bash -s -- --server-url "http://your-xentara-host:8090/mcp"
#
# (`xentara-mcp-info` on the server prints this with the right URL filled in.)
#
# What it does, and why:
#   - Installs mcp-remote (pinned) into its own folder, ~/.xentara-mcp: no -g,
#     no sudo, no changes to your npm config or PATH. Undo: rm -rf ~/.xentara-mcp
#   - Writes the config entry with ABSOLUTE paths to node and mcp-remote's
#     script. Claude Desktop is a GUI app and starts with a minimal PATH
#     (/usr/bin:/bin:...), so "command": "npx" - or anything relying on the
#     Homebrew/nvm PATH, including mcp-remote's own `#!/usr/bin/env node` -
#     fails to start there.
#   - Merges the entry into the existing claude_desktop_config.json (other
#     settings untouched, .bak written first), and makes sure Claude Desktop is
#     closed while doing so: it rewrites that file while running.
#
# Requires: Node.js (brew install node, or https://nodejs.org/). Bash 3.2-safe
# (macOS's built-in bash). Keep this file ASCII-only.

set -euo pipefail

SERVER_URL=""
SERVER_NAME="xentara"
CONFIG_PATH=""
MCP_REMOTE_VERSION="0.8.6"   # same pin as setup-windows-client.ps1
INSTALL_DIR="${HOME}/.xentara-mcp"

if [[ -t 1 ]]; then
    C_CYAN=$'\033[36m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_RED=$'\033[31m'; C_RESET=$'\033[0m'
else
    C_CYAN=; C_GREEN=; C_YELLOW=; C_RED=; C_RESET=
fi
step() { echo "${C_CYAN}==> $*${C_RESET}"; }
ok()   { echo "${C_GREEN}OK: $*${C_RESET}"; }
warn() { echo "${C_YELLOW}WARN: $*${C_RESET}"; }
die()  { echo "${C_RED}ERROR: $*${C_RESET}" >&2; exit 1; }

usage() {
    cat << 'EOF'
Usage: setup-macos-client.sh --server-url URL [options]

  --server-url URL          Xentara MCP HTTP server, e.g. http://192.168.1.50:8090/mcp (required)
  --server-name NAME        Key in claude_desktop_config.json (default: xentara)
  --config-path PATH        Use this claude_desktop_config.json instead of searching for it
  --mcp-remote-version VER  mcp-remote version to install (default: 0.8.6)
EOF
}

# -- Arguments ---------------------------------------------------------------
need_val() { [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value (see --help)"; }
while [[ $# -gt 0 ]]; do
    case "$1" in
        --server-url)           need_val "$@"; SERVER_URL="$2"; shift 2 ;;
        --server-url=*)         SERVER_URL="${1#*=}"; shift ;;
        --server-name)          need_val "$@"; SERVER_NAME="$2"; shift 2 ;;
        --server-name=*)        SERVER_NAME="${1#*=}"; shift ;;
        --config-path)          need_val "$@"; CONFIG_PATH="$2"; shift 2 ;;
        --config-path=*)        CONFIG_PATH="${1#*=}"; shift ;;
        --mcp-remote-version)   need_val "$@"; MCP_REMOTE_VERSION="$2"; shift 2 ;;
        --mcp-remote-version=*) MCP_REMOTE_VERSION="${1#*=}"; shift ;;
        -h|--help)              usage; exit 0 ;;
        *)                      usage >&2; die "Unknown option: $1" ;;
    esac
done
[[ -n "$SERVER_URL" ]] || { usage >&2; die "--server-url is required"; }
[[ "$SERVER_URL" =~ ^https?:// ]] || die "--server-url must start with http:// or https:// (got: $SERVER_URL)"

# -- Node.js / npm -----------------------------------------------------------
step "Checking for Node.js/npm..."
NODE_BIN="$(command -v node || true)"
NPM_BIN="$(command -v npm || true)"
[[ -n "$NODE_BIN" && -n "$NPM_BIN" ]] \
    || die "Node.js not found. Install it (brew install node, or https://nodejs.org/ LTS), then re-run."
ok "node $("$NODE_BIN" --version) at $NODE_BIN"
# mcp-remote's HTTP client (undici) wants Node >= 20.18.1.
"$NODE_BIN" -e 'const [a,b]=process.versions.node.split(".").map(Number); process.exit(a>20||(a===20&&b>=18)?0:1)' \
    || warn "Node $("$NODE_BIN" --version) is older than mcp-remote expects (>= 20.18.1). If it fails to start, update Node.js."

# -- mcp-remote, in its own folder -------------------------------------------
step "Installing mcp-remote@${MCP_REMOTE_VERSION} into ${INSTALL_DIR}..."
mkdir -p "$INSTALL_DIR"
NPM_CONFIG_UPDATE_NOTIFIER=false "$NPM_BIN" install --prefix "$INSTALL_DIR" --no-audit --no-fund --loglevel=error "mcp-remote@${MCP_REMOTE_VERSION}" \
    || die "npm install failed (see the error above)."

# Resolve its entry script from package.json rather than hard-coding the path.
MCP_REMOTE_JS="$("$NODE_BIN" -e '
const path = require("path");
const dir = path.join(process.argv[1], "node_modules", "mcp-remote");
let bin = require(path.join(dir, "package.json")).bin;
if (bin && typeof bin === "object") bin = bin["mcp-remote"];
if (!bin) process.exit(1);
process.stdout.write(path.join(dir, bin));
' "$INSTALL_DIR")" || die "Could not find mcp-remote's entry script in ${INSTALL_DIR}."
[[ -f "$MCP_REMOTE_JS" ]] || die "mcp-remote's entry script is missing: $MCP_REMOTE_JS"
ok "mcp-remote: $MCP_REMOTE_JS"

# -- Find claude_desktop_config.json -------------------------------------------
# Same rules as setup-windows-client.ps1: newer per-account layout
# (Claude-Data/claude_<id>/) wins over the older Claude/ folder, so a stale
# leftover there can't be picked; within it, the most recently modified file.
step "Locating Claude Desktop config..."
SUPPORT_DIR="${HOME}/Library/Application Support"
if [[ -n "$CONFIG_PATH" ]]; then
    [[ -f "$CONFIG_PATH" ]] || die "--config-path not found: $CONFIG_PATH"
else
    CANDIDATES=()
    shopt -s nullglob
    NEW_LAYOUT=( "$SUPPORT_DIR"/Claude-Data/*/claude_desktop_config.json )
    shopt -u nullglob
    if [[ ${#NEW_LAYOUT[@]} -gt 0 ]]; then
        while IFS= read -r f; do CANDIDATES+=("$f"); done < <(ls -t -- "${NEW_LAYOUT[@]}")
    fi
    [[ -f "$SUPPORT_DIR/Claude/claude_desktop_config.json" ]] \
        && CANDIDATES+=("$SUPPORT_DIR/Claude/claude_desktop_config.json")

    if [[ ${#CANDIDATES[@]} -eq 0 ]]; then
        # Nothing yet (Claude Desktop never started, or never wrote one):
        # create it at the documented macOS location.
        CONFIG_PATH="$SUPPORT_DIR/Claude/claude_desktop_config.json"
        mkdir -p "$(dirname "$CONFIG_PATH")"
        warn "No existing config found; creating $CONFIG_PATH"
    else
        CONFIG_PATH="${CANDIDATES[0]}"
        if [[ ${#CANDIDATES[@]} -gt 1 ]]; then
            warn "Found ${#CANDIDATES[@]} config files; using the first (newest location, most recently modified):"
            for f in "${CANDIDATES[@]}"; do echo "      $f"; done
            warn "If that's the wrong one, re-run with --config-path \"<path>\"."
        fi
    fi
fi
ok "Config: $CONFIG_PATH"

# -- Claude Desktop must be closed -----------------------------------------------
# It rewrites this file while running, which can overwrite the entry below.
if command -v pgrep >/dev/null 2>&1 && pgrep -x Claude >/dev/null 2>&1; then
    warn "Claude Desktop is running and must be closed while the config is changed."
    ANSWER=""
    # stdin is the script itself under `curl | bash`, so ask on the terminal.
    { read -r -p "Quit Claude Desktop now? [Y/n] " ANSWER < /dev/tty; } 2>/dev/null || ANSWER=""
    if [[ ! "$ANSWER" =~ ^[Nn] ]]; then
        osascript -e 'quit app "Claude"' >/dev/null 2>&1 || true
    fi
    for _ in $(seq 1 30); do
        pgrep -x Claude >/dev/null 2>&1 || break
        sleep 1
    done
    pgrep -x Claude >/dev/null 2>&1 \
        && die "Claude Desktop is still running. Quit it (Claude > Quit, or Cmd+Q), then re-run."
    ok "Claude Desktop is closed."
fi

# -- Add / update the entry ------------------------------------------------------
# node is guaranteed here (unlike jq/python3 on a stock Mac). Parses the whole
# file and writes it back, so other settings and servers are left untouched.
# The .bak is written only once the file has parsed, right before the write -
# backing up first would replace a previous good .bak with a broken file.
RESULT="$("$NODE_BIN" -e '
const fs = require("fs");
const [file, name, nodeBin, script, url] = process.argv.slice(1);
let raw = "";
try { raw = fs.readFileSync(file, "utf8"); } catch (e) {}
raw = raw.replace(/^\uFEFF/, "");
let cfg = {};
if (raw.trim()) {
    try { cfg = JSON.parse(raw); }
    catch (e) { console.error("The existing config is not valid JSON (" + e.message + ")."); process.exit(2); }
}
if (cfg === null || typeof cfg !== "object" || Array.isArray(cfg)) {
    console.error("The existing config is not a JSON object."); process.exit(2);
}
if (!cfg.mcpServers || typeof cfg.mcpServers !== "object") cfg.mcpServers = {};
const existed = Object.prototype.hasOwnProperty.call(cfg.mcpServers, name);
cfg.mcpServers[name] = {
    command: nodeBin,
    args: [script, url, "--allow-http", "--transport", "http-only"]
};
const backedUp = raw.trim() !== "";
if (backedUp) fs.copyFileSync(file, file + ".bak");
fs.writeFileSync(file, JSON.stringify(cfg, null, 2) + "\n");
process.stdout.write((existed ? "updated" : "added") + (backedUp ? " bak" : ""));
' "$CONFIG_PATH" "$SERVER_NAME" "$NODE_BIN" "$MCP_REMOTE_JS" "$SERVER_URL")" \
    || die "Config not changed. Fix the JSON in $CONFIG_PATH (a common cause: a snippet pasted inside it as a second { }), then re-run."

[[ "$RESULT" == *" bak" ]] && ok "Backed up previous config to ${CONFIG_PATH}.bak"
if [[ "$RESULT" == updated* ]]; then
    ok "Updated existing '$SERVER_NAME' entry (other settings untouched)."
else
    ok "Added '$SERVER_NAME' entry (other settings untouched)."
fi

echo ""
echo "${C_GREEN}Done. Start Claude Desktop and ask: \"What Xentara version is running?\"${C_RESET}"
echo "Undo: restore ${CONFIG_PATH}.bak (or remove the '$SERVER_NAME' entry), then: rm -rf ${INSTALL_DIR}"
