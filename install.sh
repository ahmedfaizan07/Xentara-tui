#!/usr/bin/env bash
set -euo pipefail

# ── Xentara TUI Installer ────────────────────────────────────────────────────
# Installs xentara-tui.php (+ its shared library) as a system command
# 'xentara-tui', and optionally sets up the Xentara MCP server too.
#
# Usage:
#   ./install.sh                     # installs to ~/.local (user); prompts about the MCP server if interactive
#   sudo ./install.sh                # installs to /usr/local (system-wide)
#   ./install.sh --with-mcp          # also install the MCP server (stdio only), no prompt
#   ./install.sh --with-mcp-http     # also run it as a persistent HTTP service (systemd), port 8090
#   ./install.sh --with-mcp-http=PORT   # same, on a specific port
#
# --with-mcp-http is for when the MCP client (e.g. Claude Desktop) runs on a
# different machine than this one — it runs the MCP server once, persistently,
# so that other machine connects over the network with no PHP/Composer of its
# own (via the `mcp-remote` bridge — see the printed instructions at the end).

APP_NAME="xentara-tui"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE="${SCRIPT_DIR}/xentara-tui.php"
SRC_DIR="${SCRIPT_DIR}/src"
MCP_SOURCE_DIR="${SCRIPT_DIR}/mcp-server"

# Colors
C_RESET='\033[0m'
C_BOLD='\033[1m'
C_RED='\033[31m'
C_GREEN='\033[32m'
C_CYAN='\033[36m'
C_YELLOW='\033[33m'

info()  { echo -e "${C_CYAN}${C_BOLD}[INFO]${C_RESET}  $*"; }
ok()    { echo -e "${C_GREEN}${C_BOLD}[OK]${C_RESET}    $*"; }
warn()  { echo -e "${C_YELLOW}${C_BOLD}[WARN]${C_RESET}  $*"; }
fail()  { echo -e "${C_RED}${C_BOLD}[FAIL]${C_RESET}  $*"; exit 1; }

echo -e "${C_BOLD}${C_CYAN}"
echo "  ⚡ Xentara TUI Installer"
echo -e "  ========================${C_RESET}"
echo ""

# ── Parse flags ────────────────────────────────────────────────────────────────
WITH_MCP=0
WITH_MCP_HTTP=0
MCP_HTTP_PORT=8090
for arg in "$@"; do
    case "$arg" in
        --with-mcp) WITH_MCP=1 ;;
        --with-mcp-http) WITH_MCP=1; WITH_MCP_HTTP=1 ;;
        --with-mcp-http=*) WITH_MCP=1; WITH_MCP_HTTP=1; MCP_HTTP_PORT="${arg#*=}" ;;
        *) fail "Unknown option: $arg" ;;
    esac
done

# ── Check source files exist ─────────────────────────────────────────────────
[[ -f "$SOURCE" ]] || fail "Cannot find ${SOURCE}"
[[ -f "${SRC_DIR}/XentaraClient.php" ]] || fail "Cannot find ${SRC_DIR}/XentaraClient.php"

# ── Check PHP ─────────────────────────────────────────────────────────────────
info "Checking PHP..."
if ! command -v php &>/dev/null; then
    fail "PHP is not installed. Install PHP 8.1+ with: sudo apt install php-cli php-mbstring"
fi
PHP_BIN="$(command -v php)"

PHP_VER=$(php -r 'echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION;')
PHP_MAJOR=$(php -r 'echo PHP_MAJOR_VERSION;')
PHP_MINOR=$(php -r 'echo PHP_MINOR_VERSION;')

if (( PHP_MAJOR < 8 || (PHP_MAJOR == 8 && PHP_MINOR < 1) )); then
    fail "PHP ${PHP_VER} found, but 8.1+ is required."
fi
ok "PHP ${PHP_VER}"

# ── Check required extensions ─────────────────────────────────────────────────
MISSING_EXT=()
for ext in sockets openssl mbstring; do
    if php -m 2>/dev/null | grep -qi "^${ext}$"; then
        ok "Extension: ${ext}"
    else
        MISSING_EXT+=("$ext")
        warn "Missing extension: ${ext}"
    fi
done

if (( ${#MISSING_EXT[@]} > 0 )); then
    echo ""
    warn "Install missing extensions with:"
    echo "  sudo apt install $(printf "php-${PHP_VER}-%s " "${MISSING_EXT[@]}")"
    echo "  or: sudo apt install $(printf "php-%s " "${MISSING_EXT[@]}")"
    echo ""
    fail "Cannot continue without required extensions."
fi

# ── Ask about the MCP server (only if not already decided by a flag) ─────────
# Skip the prompt entirely when stdin isn't a TTY (e.g. curl | bash), so the
# existing one-line install keeps installing the TUI only, unchanged.
if [[ $WITH_MCP -eq 0 ]] && [[ -t 0 ]]; then
    echo ""
    read -r -p "Also install the Xentara MCP server, so an AI assistant can use these tools? [y/N] " REPLY || REPLY=""
    if [[ "$REPLY" =~ ^[Yy]$ ]]; then
        WITH_MCP=1
    fi
fi

if [[ $WITH_MCP -eq 1 ]] && [[ $WITH_MCP_HTTP -eq 0 ]] && [[ -t 0 ]]; then
    read -r -p "Also run it as a persistent network service (HTTP), so a remote machine can connect without installing PHP/Composer? [y/N] " REPLY || REPLY=""
    if [[ "$REPLY" =~ ^[Yy]$ ]]; then
        WITH_MCP_HTTP=1
    fi
fi

# ── Determine install + share directories ─────────────────────────────────────
if [[ $EUID -eq 0 ]]; then
    INSTALL_DIR="/usr/local/bin"
    SHARE_DIR="/usr/local/share/xentara-tui"
else
    INSTALL_DIR="${HOME}/.local/bin"
    SHARE_DIR="${HOME}/.local/share/xentara-tui"
    mkdir -p "$INSTALL_DIR"
fi

# ── Install the app payload (script + shared library) into the share dir ─────
info "Installing to ${SHARE_DIR}..."
mkdir -p "${SHARE_DIR}/src"
cp "$SOURCE" "${SHARE_DIR}/xentara-tui.php"
cp "${SRC_DIR}/XentaraClient.php" "${SHARE_DIR}/src/XentaraClient.php"
ok "Installed: ${SHARE_DIR}/xentara-tui.php"

# ── Put a thin launcher on PATH ────────────────────────────────────────────────
DEST="${INSTALL_DIR}/${APP_NAME}"
cat > "$DEST" << EOF
#!/usr/bin/env bash
exec php "${SHARE_DIR}/xentara-tui.php" "\$@"
EOF
chmod +x "$DEST"
ok "Linked: ${DEST}"

# ── Check PATH ────────────────────────────────────────────────────────────────
if ! echo "$PATH" | tr ':' '\n' | grep -qx "$INSTALL_DIR"; then
    PATH_LINE="export PATH=\"${INSTALL_DIR}:\$PATH\""
    if ! grep -qF "$PATH_LINE" "${HOME}/.bashrc" 2>/dev/null; then
        [[ -f "${HOME}/.bashrc" ]] && echo "" >> "${HOME}/.bashrc"
        echo "# Added by xentara-tui installer" >> "${HOME}/.bashrc"
        echo "$PATH_LINE" >> "${HOME}/.bashrc"
        ok "Added ${INSTALL_DIR} to ~/.bashrc — run: source ~/.bashrc"
    else
        info "${INSTALL_DIR} already in ~/.bashrc — run: source ~/.bashrc"
    fi
    export PATH="${INSTALL_DIR}:${PATH}"
fi

# ── Optionally install the MCP server ─────────────────────────────────────────
if [[ $WITH_MCP -eq 1 ]]; then
    echo ""
    info "Setting up the Xentara MCP server..."
    [[ -d "$MCP_SOURCE_DIR" ]] || fail "Cannot find ${MCP_SOURCE_DIR}"
    if ! command -v composer &>/dev/null; then
        fail "Composer is not installed. Install it from https://getcomposer.org/ and re-run: ./install.sh --with-mcp"
    fi

    MCP_DEST="${SHARE_DIR}/mcp-server"
    mkdir -p "$MCP_DEST"
    cp "${MCP_SOURCE_DIR}/composer.json" "$MCP_DEST/"
    [[ -f "${MCP_SOURCE_DIR}/composer.lock" ]] && cp "${MCP_SOURCE_DIR}/composer.lock" "$MCP_DEST/"
    cp "${MCP_SOURCE_DIR}/server.php" "$MCP_DEST/"
    cp "${MCP_SOURCE_DIR}/http-server.php" "$MCP_DEST/"
    cp "${MCP_SOURCE_DIR}/XentaraTools.php" "$MCP_DEST/"
    ok "Copied MCP server to ${MCP_DEST}"

    info "Running composer install (this contacts packagist.org)..."
    (cd "$MCP_DEST" && composer install --no-dev --no-interaction) || fail "composer install failed in ${MCP_DEST}"
    ok "MCP server dependencies installed"

    # ── Optionally run it as a persistent HTTP service (systemd) ──────────────
    if [[ $WITH_MCP_HTTP -eq 1 ]]; then
        echo ""
        info "Setting up the MCP server as a persistent HTTP service on port ${MCP_HTTP_PORT}..."

        DEFAULT_ALLOWED_HOSTS="$(hostname).local,$(hostname -I 2>/dev/null | awk '{print $1}')"
        ALLOWED_HOSTS="${XENTARA_MCP_ALLOWED_HOSTS:-$DEFAULT_ALLOWED_HOSTS}"

        if [[ $EUID -eq 0 ]]; then
            UNIT_PATH="/etc/systemd/system/xentara-mcp.service"
            RUN_AS_USER="${SUDO_USER:-root}"
            [[ "$RUN_AS_USER" == "root" ]] && warn "Running the service as root — re-run with 'sudo' from a normal user account to run it as that user instead."
            cat > "$UNIT_PATH" << EOF
[Unit]
Description=Xentara MCP HTTP server
After=network.target

[Service]
Type=simple
User=${RUN_AS_USER}
Environment=XENTARA_MCP_ALLOWED_HOSTS=${ALLOWED_HOSTS}
Environment=XENTARA_MCP_ALLOW_WRITE=0
ExecStart=${PHP_BIN} -S 0.0.0.0:${MCP_HTTP_PORT} ${SHARE_DIR}/mcp-server/http-server.php
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
            systemctl daemon-reload
            if systemctl enable --now xentara-mcp; then
                ok "Service installed and started: xentara-mcp (systemctl status xentara-mcp)"
            else
                warn "Could not start the systemd service — check: systemctl status xentara-mcp"
            fi
        else
            UNIT_DIR="${HOME}/.config/systemd/user"
            mkdir -p "$UNIT_DIR"
            cat > "${UNIT_DIR}/xentara-mcp.service" << EOF
[Unit]
Description=Xentara MCP HTTP server
After=network.target

[Service]
Type=simple
Environment=XENTARA_MCP_ALLOWED_HOSTS=${ALLOWED_HOSTS}
Environment=XENTARA_MCP_ALLOW_WRITE=0
ExecStart=${PHP_BIN} -S 0.0.0.0:${MCP_HTTP_PORT} ${SHARE_DIR}/mcp-server/http-server.php
Restart=on-failure

[Install]
WantedBy=default.target
EOF
            systemctl --user daemon-reload
            if systemctl --user enable --now xentara-mcp; then
                ok "Service installed and started: xentara-mcp (systemctl --user status xentara-mcp)"
                if loginctl enable-linger "$(whoami)" 2>/dev/null; then
                    ok "Linger enabled — the service keeps running after you log out"
                else
                    warn "Could not enable linger — the service will stop when you log out unless you run: sudo loginctl enable-linger $(whoami)"
                fi
            else
                warn "Could not start the systemd --user service — check: systemctl --user status xentara-mcp"
            fi
        fi

        echo ""
        warn "Firewall: make sure port ${MCP_HTTP_PORT}/tcp is reachable from your client machine, e.g.: sudo ufw allow ${MCP_HTTP_PORT}/tcp"
    fi
fi

# ── Done ──────────────────────────────────────────────────────────────────────
echo ""
echo -e "${C_GREEN}${C_BOLD}Installation complete!${C_RESET}"
echo ""
echo -e "  Run:  ${C_BOLD}${APP_NAME}${C_RESET}                           (first run will prompt for credentials)"
echo -e "  Or:   ${C_BOLD}${APP_NAME} --host h --port p --user u --pass p${C_RESET}"
echo -e "  Reset:${C_BOLD} ${APP_NAME} --reset-config${C_RESET}             (clear saved credentials)"
echo ""
echo "  Config: ~/.config/xentara-tui/config.json"
echo ""

if [[ $WITH_MCP -eq 1 ]]; then
    echo -e "${C_CYAN}${C_BOLD}MCP server${C_RESET}"
    echo ""
    echo "  Reads XENTARA_HOST / XENTARA_PORT / XENTARA_USER / XENTARA_PASS env vars,"
    echo "  falling back to the same saved config as ${APP_NAME} above."
    echo "  Set XENTARA_MCP_ALLOW_WRITE=1 to enable the write tool (off by default)."
    echo ""

    if [[ $WITH_MCP_HTTP -eq 1 ]]; then
        echo "  Running persistently as an HTTP service at: http://$(echo "$ALLOWED_HOSTS" | cut -d, -f1):${MCP_HTTP_PORT}/mcp"
        echo ""
        echo "  Use this from a client on a DIFFERENT machine — no PHP/Composer needed there,"
        echo "  just Node.js (via npx). In that machine's Claude Desktop config:"
        cat << EOF
    {
      "mcpServers": {
        "xentara": {
          "command": "npx",
          "args": ["mcp-remote@latest", "http://$(echo "$ALLOWED_HOSTS" | cut -d, -f1):${MCP_HTTP_PORT}/mcp", "--allow-http", "--transport", "http-only"]
        }
      }
    }
EOF
        echo ""
        echo "  (Claude Code on that machine can instead use \"type\": \"http\", \"url\": \"http://$(echo "$ALLOWED_HOSTS" | cut -d, -f1):${MCP_HTTP_PORT}/mcp\" directly — no bridge needed.)"
        echo ""
    fi

    echo "  Script: ${SHARE_DIR}/mcp-server/server.php"
    echo ""
    echo "  Use this from a client on THIS SAME machine (needs PHP/Composer here, already"
    echo "  installed above). Add it to Claude Code with:"
    echo "    claude mcp add xentara php ${SHARE_DIR}/mcp-server/server.php"
    echo ""
    echo "  Or add this to a .mcp.json / Claude Desktop config on this machine:"
    cat << EOF
    {
      "mcpServers": {
        "xentara": {
          "command": "php",
          "args": ["${SHARE_DIR}/mcp-server/server.php"],
          "env": { "XENTARA_MCP_ALLOW_WRITE": "0" }
        }
      }
    }
EOF
    echo ""
fi
