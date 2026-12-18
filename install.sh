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
fail()  {
    echo -e "${C_RED}${C_BOLD}[FAIL]${C_RESET}  $*"
    # The PATH line may already be in ~/.bashrc by the time a later step fails.
    [[ "${PATH_ADDED:-0}" -eq 1 ]] && path_reminder
    exit 1
}

# An installer can't change its parent shell's PATH, so this has to be said
# wherever the run ends — success or failure — not just once mid-output.
path_reminder() {
    echo ""
    warn "${INSTALL_DIR} was added to your PATH in ~/.bashrc. To use '${APP_NAME}' in this terminal, run:"
    echo -e "        ${C_BOLD}source ~/.bashrc${C_RESET}   (new terminals pick it up automatically)"
}

# Prints the install command for this distro's package manager.
pkg_install_cmd() {
    if   command -v apt-get &>/dev/null; then echo "sudo apt install $*"
    elif command -v dnf     &>/dev/null; then echo "sudo dnf install $*"
    elif command -v yum     &>/dev/null; then echo "sudo yum install $*"
    elif command -v pacman  &>/dev/null; then echo "sudo pacman -S $*"
    elif command -v zypper  &>/dev/null; then echo "sudo zypper install $*"
    else echo "<your package manager> install $*"
    fi
}

# Installs system packages non-interactively, via sudo unless already root.
# Returns non-zero if there's no known package manager, no sudo, or it fails.
pkg_install() {
    local sudo=""
    if [[ $EUID -ne 0 ]]; then
        command -v sudo &>/dev/null || return 1
        sudo="sudo"
    fi
    if   command -v apt-get &>/dev/null; then
        $sudo apt-get update -qq && $sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@"
    elif command -v dnf     &>/dev/null; then $sudo dnf install -y -q "$@"
    elif command -v yum     &>/dev/null; then $sudo yum install -y -q "$@"
    elif command -v pacman  &>/dev/null; then $sudo pacman -S --needed --noconfirm "$@"
    elif command -v zypper  &>/dev/null; then $sudo zypper --non-interactive install "$@"
    else return 1
    fi
}

# Installs Composer into $1 with the official installer, after verifying its
# published SHA-384 checksum (https://getcomposer.org/download/). Uses the PHP
# already found above — unlike the distro package, which can pull in its own.
install_composer() {
    local dest="$1" tmp expected actual rc
    tmp="$(mktemp -d)" || return 1
    expected="$(php -r 'echo trim((string) @file_get_contents("https://composer.github.io/installer.sig"));')"
    actual="$(php -r 'if (!@copy("https://getcomposer.org/installer", $argv[1])) exit(1);
                      echo hash_file("sha384", $argv[1]);' "${tmp}/composer-setup.php")"
    if [[ -z "$expected" || "$expected" != "$actual" ]]; then
        warn "Could not download or verify the Composer installer"
        rm -rf "$tmp"
        return 1
    fi
    php "${tmp}/composer-setup.php" --quiet --install-dir="$dest" --filename=composer
    rc=$?
    rm -rf "$tmp"
    return $rc
}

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
[[ "$MCP_HTTP_PORT" =~ ^[0-9]+$ ]] && (( MCP_HTTP_PORT >= 1 && MCP_HTTP_PORT <= 65535 )) \
    || fail "--with-mcp-http=PORT needs a port number between 1 and 65535 (got: ${MCP_HTTP_PORT})"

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

# ── Install MCP dependencies (unzip, Composer) up front ──────────────────────
# Done before anything else is installed, so if one can't be installed the run
# stops here with a fix — not halfway through, with ~/.bashrc already edited.
if [[ $WITH_MCP -eq 1 ]]; then
    if [[ $WITH_MCP_HTTP -eq 1 ]]; then
        RERUN_CMD="./install.sh --with-mcp-http"
        [[ $MCP_HTTP_PORT != 8090 ]] && RERUN_CMD+="=${MCP_HTTP_PORT}"
    else
        RERUN_CMD="./install.sh --with-mcp"
    fi

    # Composer extracts its downloads with the zip extension or unzip/7z;
    # without either, `composer install` dies on the first package.
    if ! php -m 2>/dev/null | grep -qi '^zip$' \
       && ! command -v unzip &>/dev/null && ! command -v 7z &>/dev/null; then
        info "Installing unzip (needed by Composer)..."
        pkg_install unzip || fail "Could not install unzip. Install it with: $(pkg_install_cmd unzip) — then re-run: ${RERUN_CMD}"
        ok "unzip installed"
    fi

    if command -v composer &>/dev/null; then
        COMPOSER_BIN="$(command -v composer)"
    elif [[ -x "${INSTALL_DIR}/composer" ]]; then
        COMPOSER_BIN="${INSTALL_DIR}/composer"
    else
        info "Installing Composer to ${INSTALL_DIR}..."
        if install_composer "$INSTALL_DIR"; then
            COMPOSER_BIN="${INSTALL_DIR}/composer"
        else
            # Fall back to the distro package (may pull in its own php-cli).
            warn "Official Composer installer failed — trying the system package instead..."
            pkg_install composer && COMPOSER_BIN="$(command -v composer)" \
                || fail "Could not install Composer. Install it from https://getcomposer.org/download/ — then re-run: ${RERUN_CMD}"
        fi
    fi
    ok "Composer: $("$COMPOSER_BIN" --version 2>/dev/null | awk '{print $3}')"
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
PATH_ADDED=0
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
    PATH_ADDED=1
fi

# ── Optionally install the MCP server ─────────────────────────────────────────
if [[ $WITH_MCP -eq 1 ]]; then
    echo ""
    info "Setting up the Xentara MCP server..."
    [[ -d "$MCP_SOURCE_DIR" ]] || fail "Cannot find ${MCP_SOURCE_DIR}"

    MCP_DEST="${SHARE_DIR}/mcp-server"
    mkdir -p "$MCP_DEST"
    cp "${MCP_SOURCE_DIR}/composer.json" "$MCP_DEST/"
    [[ -f "${MCP_SOURCE_DIR}/composer.lock" ]] && cp "${MCP_SOURCE_DIR}/composer.lock" "$MCP_DEST/"
    cp "${MCP_SOURCE_DIR}/server.php" "$MCP_DEST/"
    cp "${MCP_SOURCE_DIR}/http-server.php" "$MCP_DEST/"
    cp "${MCP_SOURCE_DIR}/XentaraTools.php" "$MCP_DEST/"
    ok "Copied MCP server to ${MCP_DEST}"

    # Client-setup instructions as a command, so they're available after install too.
    sed "s|@SHARE_DIR@|${SHARE_DIR}|" "${MCP_SOURCE_DIR}/xentara-mcp-info" > "${INSTALL_DIR}/xentara-mcp-info"
    chmod +x "${INSTALL_DIR}/xentara-mcp-info"
    ok "Installed: ${INSTALL_DIR}/xentara-mcp-info"

    info "Running composer install (this contacts packagist.org)..."
    (cd "$MCP_DEST" && "$COMPOSER_BIN" install --no-dev --no-interaction) \
        || fail "composer install failed in ${MCP_DEST}. Don't run 'composer update' or 'composer require' there, even if Composer suggests it: that installs SDK versions this server isn't written for. Instead update this checkout (git pull) and re-run: ${RERUN_CMD}"
    ok "MCP server dependencies installed"

    # ── Optionally run it as a persistent HTTP service (systemd) ──────────────
    if [[ $WITH_MCP_HTTP -eq 1 ]]; then
        echo ""
        info "Setting up the MCP server as a persistent HTTP service on port ${MCP_HTTP_PORT}..."

        # Allow this machine's IP: it's what the printed client URL uses, and it
        # works from any subnet. A hostname only works if your network's DNS
        # resolves it; add one yourself via XENTARA_MCP_ALLOWED_HOSTS if it does.
        PRIMARY_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
        ALLOWED_HOSTS="${XENTARA_MCP_ALLOWED_HOSTS:-$PRIMARY_IP}"
        if [[ -z "$ALLOWED_HOSTS" ]]; then
            warn "Could not detect this machine's IP address, so the MCP server will only accept localhost."
            warn "Once the network is up, run xentara-mcp-info: it prints the exact command to allow this machine's IP."
        fi
        # These go verbatim into a systemd unit: a newline or other stray
        # character would inject extra directives, so allow only host/IP syntax.
        # (In a bracket expression "]" must come first and "-" last: [][...-].)
        HOSTS_RE='^[][A-Za-z0-9.:,_-]+$'
        [[ -z "$ALLOWED_HOSTS" || "$ALLOWED_HOSTS" =~ $HOSTS_RE ]] \
            || fail "XENTARA_MCP_ALLOWED_HOSTS may only contain hostnames/IPs separated by commas (got: ${ALLOWED_HOSTS})"

        # systemd isn't always running (e.g. WSL without systemd enabled, containers).
        # Write the unit anyway, but don't let a missing systemctl abort the install.
        HAVE_SYSTEMD=0
        [[ -d /run/systemd/system ]] && command -v systemctl &>/dev/null && HAVE_SYSTEMD=1
        MANUAL_START="XENTARA_MCP_ALLOWED_HOSTS=${ALLOWED_HOSTS} nohup ${PHP_BIN} -S 0.0.0.0:${MCP_HTTP_PORT} ${SHARE_DIR}/mcp-server/http-server.php >/dev/null 2>&1 &"
        no_systemd_hint() {
            warn "systemd is not running here, so the MCP server was not started as a service."
            warn "Start it by hand (it stops when you log out or reboot):"
            echo "        ${MANUAL_START}"
            if grep -qi microsoft /proc/version 2>/dev/null; then
                warn "On WSL: enable systemd by adding '[boot]' and 'systemd=true' to /etc/wsl.conf,"
                warn "run 'wsl --shutdown' in Windows, reopen WSL and re-run: ${RERUN_CMD}"
            fi
        }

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
            if [[ $HAVE_SYSTEMD -eq 0 ]]; then
                no_systemd_hint
            # restart, not just enable --now: on a re-run the service is already up
            # and would keep its old port/allowed hosts until restarted.
            elif systemctl daemon-reload && systemctl enable xentara-mcp && systemctl restart xentara-mcp; then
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
            if [[ $HAVE_SYSTEMD -eq 0 ]] || ! systemctl --user show-environment &>/dev/null; then
                # No systemd, or no user manager for this session (e.g. su without a login).
                no_systemd_hint
            elif systemctl --user daemon-reload && systemctl --user enable xentara-mcp && systemctl --user restart xentara-mcp; then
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
        warn "Firewall: make sure port ${MCP_HTTP_PORT}/tcp is reachable from your client machine, e.g.: sudo ufw allow ${MCP_HTTP_PORT}/tcp  (or with firewalld: sudo firewall-cmd --permanent --add-port=${MCP_HTTP_PORT}/tcp && sudo firewall-cmd --reload)"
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
    # Same output as running `xentara-mcp-info` later — one source for both.
    "${INSTALL_DIR}/xentara-mcp-info" || true
fi

[[ $PATH_ADDED -eq 1 ]] && path_reminder
exit 0
