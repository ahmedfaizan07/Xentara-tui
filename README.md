# ⚡ Xentara TUI

A terminal user interface for browsing and monitoring the [Xentara](https://www.xentara.io/) model tree in real time via the Xentara WebSocket API — with an optional [MCP server](#mcp-server-ai-integration) so an AI assistant can browse and read/write the same tree.

![PHP 8.1+](https://img.shields.io/badge/PHP-8.1%2B-blue)
![License](https://img.shields.io/badge/license-GPL--3.0-blue)
![Platform](https://img.shields.io/badge/platform-Linux-lightgrey)

---

## Features

- **Model Tree Browser** — Navigate the full Xentara element hierarchy with keyboard controls
- **Real-Time Values** — Live attribute updates via WebSocket subscriptions (no polling)
- **Quality Indicators** — Color-coded quality badges (Good/Acceptable/Unreliable/Bad)
- **Category Icons** — Visual icons for Data Points, Devices, Timers, Groups, and more
- **Zero Dependencies** — Pure PHP, no Composer packages or external libraries required for the TUI itself
- **Credential Persistence** — First-run setup wizard saves config to `~/.config/xentara-tui/config.json`
- **Flicker-Free Rendering** — Partial redraws and cursor-home technique for smooth updates
- **Auto-Reconnect** — If Xentara stops, press `c` to reconnect without losing your TUI session
- **Write Values** — Write to writable attributes (e.g. Registers) directly from the TUI with `w`
- **MCP Server (optional)** — Let an AI assistant browse and read/write the same model tree; see [mcp-server/README.md](mcp-server/README.md)

## Screenshots

```
  ⚡ Xentara TUI   Xentara Root › devices  ● LIVE
 ┌─ Model Tree ────────────────┐┌─ Element Detail ────────────────────────┐
 │ ⚙ myDevice                  ││ ⚙ myDevice.temperatures.sensor1        │
 │ ⚙ anotherDevice             ││ ─────────────────────────────────────── │
 │ ◆ sensor1              ◀   ││ UUID      550e8400-e29b-41d4-a716-4466 │
 │ ◆ sensor2                   ││ Category  Data Point                    │
 │ ⏱ updateTimer                ││                                        │
 │                              ││ ▸ Attributes ●                         │
 │                              ││ ······························         │
 │                              ││ name          Temperature Sensor 1     │
 │                              ││ type          xentara.io/temperature   │
 │                              ││ quality       ● Good                   │
 │                              ││ value         23.456789                │
 └──────────────────────────────┘└────────────────────────────────────────┘
  Ready.                    ↑↓ nav  ↵ enter  ⌫ back  r read  w write  q quit
```

---

## Requirements

| Requirement       | Version   | Notes                                    |
|-------------------|-----------|------------------------------------------|
| **PHP**           | 8.1+      | CLI (`php-cli`)                          |
| **ext-sockets**   | —         | WebSocket communication                  |
| **ext-openssl**   | —         | TLS/SSL for secure WebSocket (WSS)       |
| **ext-mbstring**  | —         | Unicode text handling in the TUI          |
| **Terminal**      | VT100+    | Any modern terminal (gnome-terminal, kitty, alacritty, Windows Terminal) |
| **Xentara**       | 2.0+      | Running with WebSocket API enabled       |

> **Important:** Xentara must be running on the target machine for the WebSocket connection to succeed. If Xentara is installed but not started, open a terminal on that machine and run `xentara` to start it. If the Xentara process is stopped while the TUI is open, the TUI will detect the disconnection and let you press `c` to reconnect once Xentara is running again.

### Checking Requirements

```bash
# Check PHP version
php -v

# Check installed extensions
php -m | grep -iE 'sockets|openssl|mbstring'
```

### Installing Requirements (Ubuntu/Debian)

```bash
sudo apt update
sudo apt install php-cli php-sockets php-mbstring
# openssl is usually included with php-cli
```

### Installing Requirements (Fedora/RHEL)

```bash
sudo dnf install php-cli php-sockets php-mbstring php-openssl
```

### Installing Requirements (Arch Linux)

```bash
sudo pacman -S php
# Extensions are typically included
```

---

## Quick Start

### Option 1: One-Line Install from GitHub

```bash
git clone https://github.com/ahmedfaizan07/xentara-tui.git
cd xentara-tui
./install.sh
```

Then run:

```bash
xentara-tui
```

### Option 2: Run Directly (No Install)

```bash
git clone https://github.com/ahmedfaizan07/xentara-tui.git
cd xentara-tui
php xentara-tui.php
```

### Option 3: curl One-Liner

```bash
curl -sL https://raw.githubusercontent.com/ahmedfaizan07/xentara-tui/main/install.sh | bash
```


---

## Installation

### Using the Installer Script

The installer checks PHP version, verifies required extensions, and installs the tool (as a thin launcher on your PATH backed by `~/.local/share/xentara-tui/` or `/usr/local/share/xentara-tui/`):

```bash
# User install (no sudo needed) — installs to ~/.local/
./install.sh

# System-wide install — installs to /usr/local/
sudo ./install.sh

# Also set up the MCP server (see Features above), no prompt
./install.sh --with-mcp

# Same, but also run it as a persistent HTTP service for a remote MCP client
./install.sh --with-mcp-http
```

Run with no flags and an interactive terminal, and the installer will also ask whether to set up the MCP server. If `~/.local/bin` isn't in your PATH, the installer adds it to `~/.bashrc` for you automatically.

### Manual Install

```bash
# Copy the script and its shared library, preserving the relative layout
sudo mkdir -p /usr/local/share/xentara-tui
sudo cp xentara-tui.php /usr/local/share/xentara-tui/
sudo cp -r src /usr/local/share/xentara-tui/

# Put a launcher on PATH
printf '#!/usr/bin/env bash\nexec php "/usr/local/share/xentara-tui/xentara-tui.php" "$@"\n' | sudo tee /usr/local/bin/xentara-tui > /dev/null
sudo chmod +x /usr/local/bin/xentara-tui
```

### Upgrading from an Older Version

If you installed before the MCP server existed, your `xentara-tui` command still works exactly as before and won't suddenly break — older versions were a single self-contained file with no dependency on anything else. It just won't have any of the newer fixes, and there's no MCP server to enable yet.

**Installed via `install.sh`:** just re-run it — safe to do any time, re-running never touches your saved config (`~/.config/xentara-tui/config.json`):
```bash
git pull   # or re-clone if you don't have a checkout anymore
./install.sh                 # add --with-mcp or --with-mcp-http if you also want the MCP server now
```
This replaces the old single-file install with the current layout (a small launcher plus `~/.local/share/xentara-tui/`, described above) automatically — nothing to do by hand.

**Installed manually (not via `install.sh`):** the manual steps changed — this version needs `src/XentaraClient.php` copied alongside `xentara-tui.php`, not just the one file like before. Re-do the [Manual Install](#manual-install) steps above as currently written, rather than repeating whatever you copied last time.

---

## Usage

### First Run (Interactive Setup)

On the first run, you'll be prompted for connection details:

```
── Xentara TUI Setup ──
No saved configuration found. Enter connection details:

  Host [localhost]: 192.168.1.100
  Port [8080]: 8443
  Username [xentara]: admin
  Password: ********

Config saved to /home/user/.config/xentara-tui/config.json
Connecting to wss://192.168.1.100:8443 as admin...
Connected!
```

Credentials are saved and reused automatically on subsequent runs.

### Subsequent Runs

```bash
# Uses saved config
xentara-tui

# Override specific settings for this session (does not change saved config)
xentara-tui --host 10.0.0.5

# Override all settings
xentara-tui --host 10.0.0.5 --port 8443 --user admin --pass secret

# Delete saved config and re-prompt
xentara-tui --reset-config

# Enable debug logging to /tmp/xentara-debug.log
xentara-tui --debug
```

### Command-Line Flags

| Flag              | Description                                   | Default      |
|-------------------|-----------------------------------------------|--------------|
| `--host <host>`   | Xentara server hostname or IP                 | `localhost`  |
| `--port <port>`   | WebSocket API port                            | `8080`       |
| `--user <user>`   | Authentication username                       | `xentara`    |
| `--pass <pass>`   | Authentication password                       | *(prompted)* |
| `--debug`         | Write debug log to `/tmp/xentara-debug.log`   | off          |
| `--reset-config`  | Delete saved config and re-prompt             | —            |

---

## Keyboard Controls

| Key          | Action                                           |
|--------------|--------------------------------------------------|
| `↑` / `↓`    | Move cursor up/down in the model tree            |
| `Enter`      | Drill into selected element (browse children)    |
| `Backspace`  | Go back up one level                             |
| `r`          | Read/refresh attributes for the selected element |
| `w`          | Write a value to the selected element's attribute |
| `c`          | Reconnect to Xentara after a connection loss     |
| `q`          | Quit the application                             |

---

## Configuration

Config is stored at `~/.config/xentara-tui/config.json` with permissions `0600` (owner read/write only).

```json
{
    "host": "localhost",
    "port": 8080,
    "user": "xentara",
    "pass": "your-password"
}
```

To change stored credentials, either:
- Edit the file directly
- Run `xentara-tui --reset-config` to re-prompt
- Run with `--host`/`--port`/`--user`/`--pass` flags to override for one session

---

## MCP Server (AI Integration)

An optional [MCP](https://modelcontextprotocol.io/) server lets an AI assistant (e.g. Claude Code) browse the same Xentara model tree and read (and optionally write) element attributes, using the same connection this TUI uses. It lives in [mcp-server/](mcp-server/) and is built on the official `mcp/sdk` Composer package — the only Composer dependency anywhere in this repo (the TUI itself stays zero-dependency).

### Setup

```bash
# Same machine as the MCP client (e.g. Claude Code) — stdio, no network port:
./install.sh --with-mcp

# MCP client on a DIFFERENT machine — runs persistently as an HTTP service
# (systemd), so that machine needs no PHP/Composer at all:
./install.sh --with-mcp-http

# Or set either up manually — see mcp-server/README.md
cd mcp-server
composer install
```

### Credentials

Reuses the TUI's saved config (`~/.config/xentara-tui/config.json`) by default. Override with env vars — the recommended way to configure it from an MCP host, since that's where most hosts let you set per-server environment:

| Env var | Overrides |
|---|---|
| `XENTARA_HOST` / `XENTARA_PORT` / `XENTARA_USER` / `XENTARA_PASS` | connection details |
| `XENTARA_MCP_ALLOW_WRITE` | set to `1` to enable the write tool (off by default) |

If no credentials are found anywhere, it fails fast with a message on stderr — it never prompts interactively, since stdin is the JSON-RPC channel.

### Tools

| Tool | Read-only | Description |
|---|---|---|
| `xentara_server_info` | yes | Xentara version, connected user, model file path |
| `xentara_browse` | yes | List children of an element (dotted path or UUID; omit for root) |
| `xentara_lookup` | yes | Resolve a dotted primary-key path to its UUID |
| `xentara_read` | yes | Read an element's name/type/category/quality/value |
| `xentara_write` | **no** | Write a value to an element's `value` attribute — only registered when `XENTARA_MCP_ALLOW_WRITE=1`, since it can change real device/register state |

### Connecting an MCP client

Two ways to reach it: `server.php` over **stdio** (client launches it locally — needs PHP/Composer on the client's own machine), or `http-server.php` running persistently as an **HTTP** service (`--with-mcp-http` above) that a client on a different machine connects to over the network with no PHP/Composer of its own. Claude Code and Claude Desktop both work either way (Claude Desktop needs the small `mcp-remote` bridge for the HTTP path, since its config format has no native remote-server entry — `mcp-server/setup-windows-client.ps1` sets this up in one shot on Windows, including a couple of non-obvious npm/antivirus pitfalls found the hard way); ChatGPT needs the HTTP path plus real authentication in front of it, which isn't set up by default. Full setup for every case is in [mcp-server/README.md](mcp-server/README.md#connecting-an-mcp-client) — quick version for Claude Code, same machine:

```bash
claude mcp add xentara php /absolute/path/to/mcp-server/server.php
```

### Trust model

Neither transport authenticates callers. Over stdio, whoever can launch the process (i.e. whoever controls the MCP host's config) gets every tool it exposes. Over HTTP, whoever can reach the port does — the only check is that the request's `Host` header is on an explicit allowlist (`XENTARA_MCP_ALLOWED_HOSTS`), which stops DNS-rebinding attacks, not unauthorized *users* on that same network. Either way, one fixed Xentara identity is used for the server's lifetime, there's no per-caller or per-session distinction, and `XENTARA_MCP_ALLOW_WRITE` is an all-or-nothing switch for the whole model tree, not a per-element permission. This is intended for a single trusted operator on a private network, not multi-tenant or internet-facing use. See [mcp-server/README.md](mcp-server/README.md) for more detail.

---

## How It Works

### Architecture

```
┌──────────────┐     CBOR/WSS        ┌────────────┐
│  Xentara TUI │ ◀────────────────▶ │  Xentara   │
│  (PHP CLI)   │   WebSocket API     │  Server    │
└──────┬───────┘                     └────────────┘
       │
       ├── Cbor class          CBOR encoder/decoder (RFC 8949)
       ├── XentaraWsClient     WebSocket client with TLS, ping/pong, framing
       ├── XentaraApi          High-level API (browse, read, subscribe)
       └── App                 TUI rendering and navigation
```

### Protocol

The Xentara WebSocket API uses **CBOR** (Concise Binary Object Representation) over **WSS** (WebSocket Secure).

**Message format:**
```
Outer array: [ [packet1], [packet2], ... ]
Request:     [0, msgId, opcode, {params}]
Response:    [1, msgId, {result}]
Error:       [2, msgId, {0: errorCode, 1: errorMsg}]
Event:       [8, eventType, {0: timestamp, 1: elementUUID, 2: {attrId: value}}]
```

**Opcodes:**
| Code | Operation      | Description                          |
|------|----------------|--------------------------------------|
| 0    | Server Info    | Get server information               |
| 1    | Browse         | List children of an element          |
| 3    | Lookup         | Find element UUID by primary key     |
| 4    | Read           | Read attribute values                |
| 5    | Write          | Write a value to an attribute        |
| 6    | Subscribe      | Subscribe to live attribute changes  |
| 7    | Unsubscribe    | Cancel a subscription                |
| 14   | Client Hello   | Protocol version negotiation         |

**CBOR Tags:**
| Tag | Meaning                               |
|-----|---------------------------------------|
| 37  | UUID (wraps 16-byte binary)           |
| 121 | Success alternative (attribute value) |
| 122 | Error alternative (attribute missing) |

### Xentara Element Categories

| ID | Category       | Icon |
|----|----------------|------|
| 0  | Root           | ◉    |
| 1  | Group          | ▸    |
| 2  | Data Point     | ◆    |
| 3  | Timer          | ⏱    |
| 4  | Exec Track     | ⟶    |
| 5  | Exec Pipeline  | ⇉    |
| 6  | Device         | ⚙    |
| 7  | Sub Device     | ⚙    |
| 8  | Device Group   | ◫    |
| 9  | DP Group       | ◫    |
| 10 | Transaction    | ⇄    |
| 11 | Microservice   | μ    |
| 12 | AI             | ⬡    |
| 13 | Data Storage   | ⛁    |
| 14 | Ext Interface  | ⇌    |
| 15 | Special        | ★    |

---

## Troubleshooting

### Connection Refused

```
Connection failed: TCP connect failed: Connection refused (111)
```

- Verify Xentara is running and the WebSocket API is enabled
- Check host and port: `curl -k https://localhost:8080/api/ws`
- Check firewall: `sudo ufw allow 8080/tcp`

### SSL Errors

```
Connection failed: SSL operation failed
```

- Xentara uses self-signed certificates by default — this client accepts them
- If using a custom CA, you may need to update the SSL context in the source

### Authentication Failed

```
WebSocket upgrade failed: HTTP/1.1 401 Unauthorized
```

- Check username and password
- Reset config: `xentara-tui --reset-config`

### Broken Pipe / Connection Drops

- If Xentara is stopped or restarted, the TUI will show a **Connection Lost** overlay
- Press `c` to reconnect — the TUI will restore your navigation position automatically
- If running through a proxy, ensure WebSocket connections aren't being terminated
- Enable debug mode to see raw traffic: `xentara-tui --debug`

### Missing PHP Extensions

```bash
# Check what's installed
php -m

# Install missing extensions (Ubuntu/Debian)
sudo apt install php-sockets php-mbstring

# Restart if needed
sudo systemctl restart php*-fpm
```

### MCP Server: "no credentials found"

The MCP server never prompts interactively (stdin is the JSON-RPC channel) — it fails fast instead. Either run `xentara-tui` once on that machine to create a saved config, or set `XENTARA_HOST`/`XENTARA_PORT`/`XENTARA_USER`/`XENTARA_PASS` in the MCP host's `env` config for the server.

### MCP Server (HTTP): `403 Forbidden: Invalid Host header`

The DNS-rebinding protection only accepts requests whose `Host` header is on `XENTARA_MCP_ALLOWED_HOSTS` (default: localhost only). A client connecting by hostname or LAN IP needs that value listed explicitly — `install.sh --with-mcp-http` sets a sensible default automatically; if you changed the hostname/IP afterward, update the systemd unit's `Environment=XENTARA_MCP_ALLOWED_HOSTS=...` line and `systemctl --user restart xentara-mcp` (or the `sudo systemctl` equivalent for a system-wide install).

### MCP Server (HTTP): client times out connecting, but the service is running

Almost always a firewall — a service listening on `0.0.0.0` is still blocked by `ufw` for traffic arriving from another machine, even though anything local (including a test from the server machine itself) works fine regardless. Check `sudo ufw status verbose` and allow the port (scoped to your LAN subnet, since this server has no authentication of its own beyond the host check):
```bash
sudo ufw allow from 192.168.1.0/24 to any port 8090 proto tcp
```
(adjust the subnet to match your network). Router/Wi-Fi "client isolation" can cause the identical symptom one layer up — if a plain `ping`/`Test-NetConnection` between the two machines also fails, that's a network setting, not this firewall rule.

### MCP Server: Claude Desktop/Code only shows some tools (e.g. no `xentara_write` after enabling it)

The client caches the tool list from when it first connected. After changing `XENTARA_MCP_ALLOW_WRITE` (or anything else server-side), fully quit the MCP client (not just close the window/start a new chat) and reopen it so it reconnects and re-fetches the tool list.

### MCP Server (Windows client via `mcp-remote`): `TAR_ENTRY_ERROR` / `MODULE_NOT_FOUND` from npm

Seen on managed/corporate Windows machines where antivirus/EDR real-time-scans `%LOCALAPPDATA%\npm-cache`, corrupting package extraction mid-write. Use `mcp-server/setup-windows-client.ps1` (see [Connecting an MCP client](#connecting-an-mcp-client)) — it relocates npm's cache/global-install directory out of `AppData` specifically to avoid this, rather than reacting to it after the fact.

---

## Debug Mode

Enable with `--debug` to write a full protocol trace to `/tmp/xentara-debug.log`:

```bash
xentara-tui --debug

# In another terminal, watch the log:
tail -f /tmp/xentara-debug.log
```

The log includes hex dumps of all sent/received CBOR frames.

**For the MCP server**, if installed via `--with-mcp-http`, its own logs (startup, connection errors) go to the systemd journal, not this file:

```bash
journalctl --user -u xentara-mcp -f
```

(or `sudo journalctl -u xentara-mcp -f` for a system-wide install). For the stdio entrypoint (`server.php`), the MCP host's own logs (e.g. Claude Desktop's `logs/mcp*.log`) show what the server wrote to stderr.

---

## Uninstall

```bash
# Remove the launcher and installed files (includes the MCP server, if installed)
rm ~/.local/bin/xentara-tui
rm -rf ~/.local/share/xentara-tui
# or if installed system-wide:
sudo rm /usr/local/bin/xentara-tui
sudo rm -rf /usr/local/share/xentara-tui

# Remove saved config
rm -rf ~/.config/xentara-tui
```

If you registered the MCP server with Claude Code, also remove that registration — deleting the files above without this leaves Claude Code trying to launch a `server.php` that no longer exists:

```bash
claude mcp remove xentara
```

Or, if you added it via `.mcp.json` instead, delete that server's entry from the file directly.

If you used `--with-mcp-http`, also stop and remove the systemd service — otherwise it keeps running, pointed at files you just deleted:

```bash
systemctl --user disable --now xentara-mcp
rm -rf ~/.config/systemd/user/xentara-mcp.service ~/.config/systemd/user/xentara-mcp.service.d
systemctl --user daemon-reload
# or, if installed system-wide (sudo ./install.sh --with-mcp-http):
sudo systemctl disable --now xentara-mcp
sudo rm /etc/systemd/system/xentara-mcp.service
sudo systemctl daemon-reload
```

On the Windows machine, if you ran `setup-windows-client.ps1`, remove the `xentara` entry from `claude_desktop_config.json` (a `.bak` of the file from before the script ran sits alongside it) and, optionally, `npm uninstall -g mcp-remote`.

---

## File Structure

```
xentara-tui/
├── xentara-tui.php        # TUI application entrypoint (ANSI rendering, App controller)
├── src/
│   └── XentaraClient.php  # Shared protocol library (CBOR, WebSocket client, XentaraApi) — no dependencies
├── mcp-server/            # Optional MCP server exposing the same tree to an AI assistant
│   ├── server.php         # stdio entrypoint (client on this same machine)
│   ├── http-server.php    # HTTP entrypoint (client on a different machine)
│   ├── XentaraTools.php   # Shared tool definitions used by both entrypoints
│   ├── setup-windows-client.ps1  # One-shot Claude Desktop (Windows) client setup for the HTTP path
│   ├── composer.json      # Requires mcp/sdk (the only Composer dependency in this repo)
│   ├── composer.lock      # Pinned dependency versions (committed — reviewable, reproducible installs)
│   ├── .gitignore         # Excludes vendor/
│   └── README.md
├── install.sh             # Linux installer script
└── README.md              # This file
```

---

## API Reference (for developers extending this)

### `src/XentaraClient.php` — shared protocol library (no dependencies, used by both the TUI and the MCP server)

| Class / Function          | Purpose                                                  |
|----------------------------|----------------------------------------------------------|
| `Cbor`                     | CBOR encoder/decoder (RFC 8949 subset)                   |
| `CborBytes`                | Wrapper for CBOR byte strings                            |
| `CborTag`                  | Wrapper for CBOR tagged values (Tag 37, 121, 122)        |
| `CborMap`                  | Force CBOR map encoding (integer keys)                   |
| `CborArray`                | Force CBOR array encoding                                |
| `XentaraWsClient`          | Low-level WebSocket client (connect, frame, ping/pong)   |
| `XentaraApi`               | High-level API (browse, read, write, subscribe, server info, etc.) |
| `uuidToBytes()`            | UUID string → 16-byte binary                             |
| `bytesToUuid()`            | 16-byte binary → UUID string                             |
| `cborUuid()`               | UUID string → CBOR Tag 37                                |
| `attrName()`               | Attribute ID → plain-text name                           |
| `elementCategory()`        | Category ID → plain-text name                            |
| `qualityName()`            | Quality ID (0-3) → plain-text name                        |
| `isConnectionLostMessage()`| Predicate: does an exception message indicate a dropped connection? |
| `normalizeBrowseEntries()` | Raw `browse()` tuples → `{key, uuid, cat}` array          |
| `parseWriteValue()`        | Typed-in string → bool/int/float/string for writing       |
| `configPath()` / `loadConfig()` / `saveConfig()` | `~/.config/xentara-tui/config.json` persistence |

### `xentara-tui.php` — TUI-only (ANSI rendering, ties into the library above)

| Class / Function     | Purpose                                                  |
|----------------------|----------------------------------------------------------|
| `App`                | TUI controller (navigation, rendering, event loop)       |
| `categoryIcon()`      | Category ID → colored Unicode icon                       |
| `categoryColor()`     | Category ID → ANSI color code                            |
| `qualityBadge()`      | Quality value → colored status badge (wraps `qualityName()`) |
| `colorValue()` / `formatValue()` | CBOR value → colored / plain display string   |

### `mcp-server/XentaraTools.php` — MCP-specific (used by both `server.php` and `http-server.php`)

| Class / Function          | Purpose                                                  |
|----------------------------|----------------------------------------------------------|
| `XentaraTools`              | Holds the connected client; implements the five `xentara_*` tools |
| `registerXentaraTools()`   | Registers the tool set on a `Server\Builder`, gating `write` on `XENTARA_MCP_ALLOW_WRITE` |
| `resolveXentaraCredentials()` | Env vars, falling back to the TUI's saved config       |
| `stripAnsi()`               | Strips ANSI codes from error messages before they reach a tool result |

---

## License

GNU GENERAL PUBLIC LICENSE Version 3, 29 June 2007. See source file header for details.
