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

The optional MCP server additionally needs Composer and `unzip` (or PHP's `zip` extension); `install.sh` installs them for you. A Windows machine running Claude Desktop needs only [Node.js](https://nodejs.org/).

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

### 1. Install the TUI

On the machine that can reach Xentara:

```bash
git clone https://github.com/ahmedfaizan07/xentara-tui.git
cd xentara-tui
./install.sh
source ~/.bashrc     # only if the installer says it added ~/.local/bin to your PATH
xentara-tui          # first run asks for host, port, user and password
```

To try it without installing, run `php xentara-tui.php` from the checkout instead.

### 2. Optional: let Claude use Xentara (MCP server)

Choose where Claude runs:

<details open>
<summary><b>Claude Desktop on another machine (Windows or macOS)</b>: the usual setup</summary>

**a) On the Xentara machine**, install with the HTTP service:

```bash
./install.sh --with-mcp-http
```

The installer installs Composer and `unzip` if they're missing (it may ask for your `sudo` password), then starts the MCP server as a background service on port 8090. If it prints a `loginctl enable-linger` warning, run that command so the service keeps running after you log out:

```bash
sudo loginctl enable-linger $USER
```

**b) Still on the Xentara machine**, show the client setup commands. Your server URL is already filled in:

```bash
xentara-mcp-info
```

Run this any time later to see them again, or save them with `xentara-mcp-info > mcp-setup.txt`.

**c) On the machine with Claude Desktop**, paste the commands from the matching section of that output. Either way, that machine needs [Node.js](https://nodejs.org/), but no PHP or Composer. They look like this, with your URL:

*Windows (PowerShell):*

```powershell
irm https://raw.githubusercontent.com/ahmedfaizan07/Xentara-tui/main/mcp-server/setup-windows-client.ps1 -OutFile setup-windows-client.ps1
$c = Get-Content .\setup-windows-client.ps1 -Raw -Encoding UTF8
Set-Content .\setup-windows-client.ps1 $c -Encoding UTF8
powershell -ExecutionPolicy Bypass -File .\setup-windows-client.ps1 -ServerUrl "http://192.168.1.50:8090/mcp"
```

*macOS (Terminal):*

```bash
curl -fsSL https://raw.githubusercontent.com/ahmedfaizan07/Xentara-tui/main/mcp-server/setup-macos-client.sh | bash -s -- --server-url "http://192.168.1.50:8090/mcp"
```

Both scripts find Claude Desktop's config file and add the `xentara` entry, keeping your other settings and a `.bak` copy. They ask you to quit Claude Desktop first, because it rewrites that file while running.

**d) Start Claude Desktop again** and ask: *"What Xentara version is running?"*

If it can't connect, test the port from that machine: `Test-NetConnection <server-ip> -Port 8090` on Windows (look for `TcpTestSucceeded : True`), or `nc -zv <server-ip> 8090` on macOS. If it fails, a firewall is blocking the port; see [Troubleshooting](#mcp-server-http-client-times-out-connecting-but-the-service-is-running).

</details>

<details>
<summary><b>Claude Code or Claude Desktop on the same machine as Xentara</b></summary>

```bash
./install.sh --with-mcp
xentara-mcp-info       # prints the exact commands below with your paths
claude mcp add xentara php ~/.local/share/xentara-tui/mcp-server/server.php
```

</details>

<details>
<summary><b>Claude Code on another machine</b></summary>

Do step **a)** above on the Xentara machine, then on the Claude Code machine:

```bash
claude mcp add --transport http xentara http://<server-ip>:8090/mcp
```

</details>

<details>
<summary><b>ChatGPT</b> (through OpenAI's Secure MCP Tunnel)</summary>

Do step **a)** above, then follow [ChatGPT, via OpenAI's Secure MCP Tunnel](mcp-server/README.md#chatgpt-via-openais-secure-mcp-tunnel). In short: create a tunnel and a key on platform.openai.com, run OpenAI's `tunnel-client` on your network pointed at the URL from `xentara-mcp-info`, and add the connector in ChatGPT with Connection **Tunnel**. No inbound port is opened.

This server has no login of its own, so anyone who can use the ChatGPT connector can use its tools. Keep it read-only (the default).

</details>

The MCP server signs in to Xentara with the TUI's saved credentials, so run `xentara-tui` once on the Xentara machine first. It is **read-only** by default; see [MCP Server](#mcp-server-ai-integration) to enable writes.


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

Run with no flags and an interactive terminal, and the installer will also ask whether to set up the MCP server.

- **PATH:** if `~/.local/bin` isn't on your PATH, the installer adds it to `~/.bashrc`. An installer can't change the shell it was started from, so run `source ~/.bashrc` once afterwards (it reminds you at the end), or open a new terminal.
- **MCP dependencies:** with `--with-mcp` / `--with-mcp-http`, missing dependencies are installed before anything else: `unzip` via your package manager (apt/dnf/yum/pacman/zypper, using `sudo`), and Composer via the official installer (checksum-verified, into `~/.local/bin`). If one can't be installed, the installer stops with the command to fix it and how to re-run.
- **`xentara-mcp-info`:** installed alongside the MCP server. It prints how to connect Claude Desktop / Claude Code, with this machine's URL filled in from the running service. The installer shows it at the end; run it again whenever you need it.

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
  Port [19670]:
  Username [xentara]: admin
  Password: ********

Config saved to /home/user/.config/xentara-tui/config.json
Connecting to wss://192.168.1.100:19670 as admin...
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
| `--port <port>`   | WebSocket API port                            | `19670`      |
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
    "port": 19670,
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

Follow [Quick Start step 2](#2-optional-let-claude-use-xentara-mcp-server). In short:

```bash
./install.sh --with-mcp-http   # Claude on ANOTHER machine: runs as an HTTP service (systemd)
./install.sh --with-mcp        # Claude on THIS machine: stdio, no network port
xentara-mcp-info               # prints the client setup for your machine, any time
```

For a manual setup without the installer, see [mcp-server/README.md](mcp-server/README.md).

To **enable the write tool** on the HTTP service, set `XENTARA_MCP_ALLOW_WRITE=1` in the service and restart it, then fully quit and reopen the MCP client:

```bash
systemctl --user edit xentara-mcp     # add:  [Service]
                                      #       Environment=XENTARA_MCP_ALLOW_WRITE=1
systemctl --user restart xentara-mcp
```

For a system-wide install (`sudo ./install.sh --with-mcp-http`), use `sudo systemctl` instead of `systemctl --user`.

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

There are two ways to reach the server:

- **stdio** (`server.php`): the client starts the server itself, so the client's machine needs PHP and Composer.
- **HTTP** (`http-server.php`, set up by `--with-mcp-http`): runs as a service, and a client on another machine connects over the network with no PHP of its own.

Claude Code and Claude Desktop work either way. Claude Desktop needs the small `mcp-remote` bridge for HTTP, because its config has no remote-server entry. On Windows, `mcp-server/setup-windows-client.ps1` sets that up, and `xentara-mcp-info` prints the exact command to run it. ChatGPT needs HTTP plus real authentication in front of it, which isn't set up by default.

Every client's config, including macOS and manual setups, is in [mcp-server/README.md](mcp-server/README.md#connecting-an-mcp-client).

### Trust model

Neither transport authenticates callers. Over stdio, whoever can launch the process (i.e. whoever controls the MCP host's config) gets every tool it exposes. Over HTTP, whoever can reach the port does — the only check is that the request's `Host` header is on an explicit allowlist (`XENTARA_MCP_ALLOWED_HOSTS`), which stops DNS-rebinding attacks, not unauthorized *users* on that same network. Either way, one fixed Xentara identity is used for the server's lifetime, there's no per-caller or per-session distinction, and `XENTARA_MCP_ALLOW_WRITE` is an all-or-nothing switch for the whole model tree, not a per-element permission. This is intended for a single trusted operator on a private network, not multi-tenant or internet-facing use. See [mcp-server/README.md](mcp-server/README.md) for more detail.

With the [ChatGPT tunnel](mcp-server/README.md#chatgpt-via-openais-secure-mcp-tunnel), the set of people who can call the tools also includes everyone who can use that ChatGPT connector, and text stored in Xentara (element names, string values) reaches the model unfiltered. Keep `XENTARA_MCP_ALLOW_WRITE=0` for a server ChatGPT can reach.

Other known limits, not yet addressed:
- **Unverified Xentara certificate:** the connection to Xentara doesn't check its TLS certificate (Xentara often uses a self-signed one). Someone who can intercept traffic between the MCP/TUI machine and a *remote* Xentara could read the credentials. Keep that path on a trusted network, or run the MCP server on the Xentara machine itself.
- **No rate limiting:** the HTTP server handles one request at a time and every tool call opens a fresh Xentara login, so a flood of requests can slow it down for everyone.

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
- Check host and port: `curl -k https://localhost:19670/api/ws`
- Check firewall: `sudo ufw allow 19670/tcp`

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

The DNS-rebinding protection only accepts requests whose `Host` header is on `XENTARA_MCP_ALLOWED_HOSTS` (default: localhost only). The host in the client's URL must be on that list. `install.sh --with-mcp-http` adds this machine's IP automatically. If the IP changed since, `xentara-mcp-info` warns you and prints the exact `systemctl edit` fix.

### MCP Server (HTTP): client times out connecting, but the service is running

Claude Desktop's log shows `ConnectTimeoutError` / `UND_ERR_CONNECT_TIMEOUT` and *"Couldn't start"*. The request never reached the server. Narrow it down from the client machine (Windows PowerShell):

```powershell
Resolve-DnsName <server-name>                      # does the name resolve, and to the right IP?
Test-NetConnection <server-ip> -Port 8090          # TcpTestSucceeded must be True
```

- **The URL uses a hostname that doesn't resolve, or resolves to the wrong IP.** Nothing here registers the server's name in DNS, so use the server's IP in the URL instead (`xentara-mcp-info` already prints it), and re-run the Windows setup script with that URL.
- **It fails even by IP: a firewall.** On the server, check which firewall is active and open the port, ideally only for your LAN subnet, since this server has no authentication beyond the host check:
  ```bash
  sudo ufw allow from 192.168.1.0/24 to any port 8090 proto tcp            # ufw (Ubuntu)
  sudo firewall-cmd --permanent --add-port=8090/tcp && sudo firewall-cmd --reload   # firewalld (Fedora/RHEL)
  sudo nft list ruleset                                                      # neither installed? check nftables
  ```
  If the server has no firewall rules at all, the block is between the machines: a router between subnets, a cloud/hypervisor security group, or Wi-Fi client isolation. If SSH (port 22) works but 8090 doesn't, ask whoever runs the network to allow TCP 8090.
- **It worked before but stopped after you logged out of the server.** The user service stops at logout unless linger is enabled: `sudo loginctl enable-linger $USER`.

### MCP Server (Windows): `Unexpected token` / `The ampersand (&) character is not allowed` running `setup-windows-client.ps1`

Windows PowerShell 5.1 misreads UTF-8 files that have no byte-order mark, and older copies of the script contained non-ASCII characters. Re-save the downloaded file, then run it again:

```powershell
$c = Get-Content .\setup-windows-client.ps1 -Raw -Encoding UTF8
Set-Content .\setup-windows-client.ps1 $c -Encoding UTF8
```

The commands from `xentara-mcp-info` already include these two lines.

### MCP install: `The zip extension and unzip/7z commands are both missing`

Composer can't unpack its downloads. Current versions of `install.sh` install `unzip` for you; with an older checkout, run `sudo apt install unzip` (or your distro's equivalent) and re-run `./install.sh --with-mcp-http`.

### MCP install: `lock file does not contain a compatible set of packages` / `affected by security advisories ("PKSA-…")`

Older checkouts pinned `mcp/sdk` 0.8.1 in a lock file that only installed on PHP 8.4+. On PHP 8.1–8.3, Composer then suggests `composer update`, which current Composer refuses because 0.8.x has a security advisory. **Don't follow Composer's suggestion** (`composer update`, `composer require mcp/sdk`): that pulls `mcp/sdk` 0.10, which this server isn't written for. The service then starts, but every request fails with HTTP 500 and Claude Desktop can't connect.

Instead, update the checkout and re-run the installer. Current versions pin `mcp/sdk` 0.9 in a lock that installs on PHP 8.1–8.5:

```bash
cd xentara-tui && git pull
./install.sh --with-mcp-http
xentara-mcp-info        # "Service: running, answering MCP requests" means it works
```

The advisory itself concerns the SDK's OAuth middleware, which this server doesn't use.

### MCP Server (HTTP): service is running, but Claude Desktop can't connect (HTTP 500)

Run `xentara-mcp-info` on the server. If it says *"running, but every request fails (HTTP 500)"*, the server's code fails on each request even though the service is up. Check the log it prints (`journalctl --user -u xentara-mcp -n 30`):

- `Class "Mcp\Server" not found`: the wrong `mcp/sdk` version is installed, usually after a manual `composer update`. Re-run the installer as in the entry above.
- `Session directory … is not writable`: the session folder belongs to another user. Current versions use one folder per user (`/tmp/xentara-mcp-sessions-<uid>`); update and re-run the installer.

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

Works for any version, old or new. Files that don't exist on your machine are skipped silently.

```bash
# 1. The installed command and files (includes the MCP server, if installed)
rm -f  ~/.local/bin/xentara-tui ~/.local/bin/xentara-mcp-info
rm -rf ~/.local/share/xentara-tui
# Only if you installed system-wide (sudo ./install.sh):
sudo rm -f  /usr/local/bin/xentara-tui /usr/local/bin/xentara-mcp-info
sudo rm -rf /usr/local/share/xentara-tui

# 2. The PATH line the installer added to ~/.bashrc
sed -i '/# Added by xentara-tui installer/,+1d' ~/.bashrc

# 3. The downloaded repository folder (adjust the path if you cloned it elsewhere)
rm -rf ~/xentara-tui

# 4. Saved login (skip this to keep it for a reinstall)
rm -rf ~/.config/xentara-tui
```

To check, open a new terminal and run `which xentara-tui`. It should print nothing; if it prints a path, delete that file too.

If you also used Composer only for this, `rm -f ~/.local/bin/composer` removes the copy the installer downloaded.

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

On the Windows machine, if you ran `setup-windows-client.ps1`, quit Claude Desktop and remove the `xentara` entry from `claude_desktop_config.json` (Claude Desktop › Settings › Extensions › Manage opens its folder; a `.bak` from before the script ran sits alongside it) and, optionally, `npm uninstall -g mcp-remote`.

On a Mac, if you ran `setup-macos-client.sh`, quit Claude Desktop, remove the `xentara` entry from `claude_desktop_config.json` (or restore the `.bak` next to it), then `rm -rf ~/.xentara-mcp`.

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
│   ├── setup-macos-client.sh     # Same, for Claude Desktop on macOS
│   ├── xentara-mcp-info   # Prints client setup for this machine (installed on PATH by install.sh)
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
