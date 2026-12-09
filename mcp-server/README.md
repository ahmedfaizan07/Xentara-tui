# Xentara MCP Server

Exposes the Xentara model tree as MCP tools, so an AI assistant can browse it and read (and optionally write) element attributes — the same data `xentara-tui` shows, over the same protocol client (`../src/XentaraClient.php`).

> **Just want it working?** Follow [Quick Start step 2](../README.md#2-optional-let-claude-use-xentara-mcp-server) in the main README: run `./install.sh --with-mcp-http`, then `xentara-mcp-info`, and paste the commands it prints on the client machine. This page covers manual setups and the details.

Two entrypoints, for two different situations:

| Entrypoint | Transport | Use when |
|---|---|---|
| `server.php` | stdio | The MCP client runs on the same machine you're setting this up on (has PHP/Composer here). |
| `http-server.php` | HTTP | The MCP client runs on a **different** machine and shouldn't need PHP/Composer installed there — this one runs once, persistently, and the client just connects to a URL. |

## Setup

```bash
composer install
```

Or let the installer do both this and the OS-level setup below: `../install.sh --with-mcp` (stdio only) or `../install.sh --with-mcp-http` (also sets up `http-server.php` as a persistent systemd service) — see the main [README](../README.md#mcp-server-ai-integration).

## Credentials

Reuses the same config as `xentara-tui`: `~/.config/xentara-tui/config.json` (run `xentara-tui` once to create it). Env vars override it, which is the recommended way to configure this server from an MCP host's config:

| Env var | Overrides |
|---|---|
| `XENTARA_HOST` | `host` |
| `XENTARA_PORT` | `port` |
| `XENTARA_USER` | `user` |
| `XENTARA_PASS` | `pass` |

If no password is found anywhere, the server fails fast with a message on stderr — it never prompts interactively, since stdin is the JSON-RPC channel.

## Tools

| Tool | Read-only | Description |
|---|---|---|
| `xentara_server_info` | yes | Xentara version, connected user, model file path |
| `xentara_browse` | yes | List children of an element (dotted path or UUID; omit for root) |
| `xentara_lookup` | yes | Resolve a dotted primary-key path to its UUID |
| `xentara_read` | yes | Read an element's name/type/category/quality/value |
| `xentara_write` | **no** | Write a value to an element's `value` attribute |

`xentara_write` is only registered when `XENTARA_MCP_ALLOW_WRITE=1` is set — it can change real device/register state on a live Xentara instance, so it's opt-in.

## Running it directly

```bash
php server.php
```

It speaks MCP over stdio — normally an MCP host launches it for you, not a human from a terminal.

## Running as a persistent HTTP service (remote clients)

Use `http-server.php` instead when the MCP client is on a different machine and you don't want to install PHP/Composer there. Run it persistently on the machine that has network access to Xentara:

```bash
XENTARA_MCP_ALLOWED_HOSTS=<this-machine's-hostname-or-IP> \
  php -S 0.0.0.0:8090 http-server.php
```

`../install.sh --with-mcp-http` does this for you as a systemd (user or system) service that survives reboots — see the main README. If setting it up by hand, keep it running with `nohup`/a systemd unit/screen/tmux rather than a foreground terminal.

**`XENTARA_MCP_ALLOWED_HOSTS` is required beyond localhost.** The SDK's DNS-rebinding protection rejects any request whose `Host` header isn't on this list (default: localhost only), and a request relayed from another machine carries *this* server's own hostname/IP in that header, not `localhost`. Comma-separated if you need more than one (e.g. a `.local` mDNS name and a raw IP).

Firewall: make sure the chosen port is reachable from the client machine (e.g. `sudo ufw allow 8090/tcp`, or `sudo firewall-cmd --permanent --add-port=8090/tcp && sudo firewall-cmd --reload` with firewalld). If it times out, see [Troubleshooting](../README.md#mcp-server-http-client-times-out-connecting-but-the-service-is-running).

**No authentication of its own beyond the host check.** Anyone who can reach the port gets every registered tool — this is a LAN/private-network tool, not one to expose past a firewall. See [Trust model](../README.md#mcp-server-ai-integration) in the main README.

## Connecting an MCP client

The `command`/`args`/`env` shape below (for `server.php`, stdio) is the same across stdio-capable clients; only the config file's location and wrapping key differ. For `http-server.php` (a different machine, no local PHP/Composer needed there), see [Claude Desktop](#claude-desktop) and [ChatGPT](#chatgpt--other-remote-capable-clients) below — both need a small bridge or native remote-server support, not the same `command`/`args` shape.

### Claude Code

**Same machine as `server.php` (stdio):**

1. Install the MCP server there if you haven't (`../install.sh --with-mcp`, or `composer install` in this directory).
2. Register it:
   ```bash
   claude mcp add xentara php /absolute/path/to/mcp-server/server.php
   ```
   Use the installed path (e.g. `~/.local/share/xentara-tui/mcp-server/server.php`) if you used `install.sh`, or this directory's `server.php` for a dev checkout.
3. Verify: `claude mcp list` should show `xentara` as connected.
4. Ask it something, e.g. *"browse the Xentara root"*.

Equivalent manual config, in `.mcp.json` (project-local) or `~/.claude.json` (user-global):
```json
{
  "mcpServers": {
    "xentara": {
      "command": "php",
      "args": ["/absolute/path/to/mcp-server/server.php"],
      "env": { "XENTARA_MCP_ALLOW_WRITE": "0" }
    }
  }
}
```

**Different machine (HTTP, no bridge needed — simpler than the Claude Desktop path below):**

Unlike Claude Desktop, Claude Code's config supports a remote URL natively, so `mcp-remote` isn't needed at all here.

1. Get `http-server.php` running persistently on the machine with Xentara access (`../install.sh --with-mcp-http` — see the main README).
2. On the Claude Code machine, register it as a `url` type server:
   ```bash
   claude mcp add --transport http xentara http://your-xentara-host:8090/mcp
   ```
   (replace `your-xentara-host` with the hostname/IP you set in `XENTARA_MCP_ALLOWED_HOSTS` on the server)

   Or in `.mcp.json`/`~/.claude.json`:
   ```json
   {
     "mcpServers": {
       "xentara": {
         "type": "http",
         "url": "http://your-xentara-host:8090/mcp"
       }
     }
   }
   ```
3. Verify: `claude mcp list` should show `xentara` as connected.
4. Firewall: make sure the port is reachable from the Claude Code machine (`sudo ufw allow from <subnet> to any port 8090 proto tcp` on the server) — see [Troubleshooting](../README.md#troubleshooting) in the main README if it times out.

### Claude Desktop

Same `mcpServers` shape, in `claude_desktop_config.json`:
- macOS: `~/Library/Application Support/Claude/claude_desktop_config.json`
- Windows: depends on the Claude Desktop version. Newer versions: `%LOCALAPPDATA%\Claude-Data\claude_<id>\claude_desktop_config.json`; older ones: `%APPDATA%\Claude\claude_desktop_config.json`. The reliable way to find it: in Claude Desktop, **Settings › Extensions › Manage** opens the folder that contains it.

```json
{
  "mcpServers": {
    "xentara": {
      "command": "php",
      "args": ["/absolute/path/to/mcp-server/server.php"],
      "env": { "XENTARA_MCP_ALLOW_WRITE": "0" }
    }
  }
}
```

Claude Desktop launches this (`server.php`) on whatever machine it itself runs on — so if Xentara is remote, that machine needs PHP 8.1+ and this repo (or at least `src/` + `mcp-server/`), with `XENTARA_HOST`/`XENTARA_PORT` pointed at the actual Xentara server. Fully quit and reopen Claude Desktop after editing the config for it to pick up the new server. Officially macOS/Windows only; there's no official Linux build.

**If you'd rather not install PHP/Composer on the Claude Desktop machine at all**, run `http-server.php` persistently on the machine that has Xentara access (see above), then point Claude Desktop at it via the `mcp-remote` bridge instead — Claude Desktop's config format has no native `url` entry, only `command`/`args`, so this npm package bridges stdio↔HTTP for it. Requires Node.js on the Claude Desktop machine — no PHP, no Composer, no copy of this repo there at all.

**Recommended: run the setup script.** `setup-windows-client.ps1` does this in one shot and avoids two real failure modes found the hard way getting this working:
- `npx mcp-remote@latest` re-resolves and re-extracts the package on *every single launch*, and on managed Windows machines antivirus/EDR real-time scanning of `%LOCALAPPDATA%\npm-cache` can corrupt that extraction (`TAR_ENTRY_ERROR`, `MODULE_NOT_FOUND` for a module that "exists" but is empty) — sporadically, so it can look like it's working, then suddenly isn't.
- Editing `claude_desktop_config.json` by hand risks clobbering other entries already in that file, and Claude Desktop won't find a global npm install unless the new PATH entry was set *before* Claude Desktop's own process started.

On the Windows machine, in PowerShell — no `git clone` needed, this pulls just the one file (this repo is otherwise a Linux/PHP project the Windows client has no other reason to check out):

```powershell
irm https://raw.githubusercontent.com/ahmedfaizan07/Xentara-tui/main/mcp-server/setup-windows-client.ps1 -OutFile setup-windows-client.ps1
powershell -ExecutionPolicy Bypass -File .\setup-windows-client.ps1 -ServerUrl "http://your-xentara-host.local:8090/mcp"
```

Replace `your-xentara-host.local` with wherever `http-server.php` is actually running (the hostname or IP you set in `XENTARA_MCP_ALLOWED_HOSTS`). Prefer the IP: `.local` names only resolve on the same subnet.

**Easiest:** run `xentara-mcp-info` on the server (installed by `install.sh --with-mcp-http`). It prints these commands with the right URL already filled in, read from the running service, plus the manual config, the Claude Code command and connection checks.

`-ExecutionPolicy Bypass` on that one invocation is what lets a freshly-downloaded, unsigned script actually run — PowerShell blocks downloaded `.ps1` files by default (a "running scripts is disabled" or "not digitally signed" error otherwise). It only affects this one command, not your system-wide policy. The script is short and plain-text (~200 lines) — worth a quick read in Notepad before running it, same as you would for any downloaded script.

**Don't double-click the `.ps1` file in File Explorer** — Windows never runs a script that way by design (it's a deliberate security measure, not a bug here); double-clicking just opens it in Notepad instead of running it. Always launch it via the PowerShell command above, not the file's icon.

Already have this repo cloned instead (e.g. you have Git for Windows installed)? Just run the script directly from `mcp-server\` without the download step.

It relocates npm's cache/global-install directory out of `AppData` before installing anything (sidesteps the AV issue rather than reacting to it), installs `mcp-remote` pinned to a known-good version (not `@latest`), and safely merges the `xentara` entry into your existing config (backing up the original first) using the resolved absolute path — no PATH-visibility guesswork. Then just fully quit and reopen Claude Desktop.

**On macOS, run `setup-macos-client.sh` instead**, in Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/ahmedfaizan07/Xentara-tui/main/mcp-server/setup-macos-client.sh | bash -s -- --server-url "http://your-xentara-host:8090/mcp"
```

It needs Node.js (`brew install node`) and no `sudo`. It does the following:

- **Installs `mcp-remote` in its own folder**, `~/.xentara-mcp`, pinned to the same version as on Windows. It doesn't touch your global npm setup or PATH.
- **Uses absolute paths to `node` and `mcp-remote`'s script in the config.** This matters on macOS because Claude Desktop is a GUI app that doesn't get your shell's PATH. Node installed with Homebrew or nvm isn't visible to it, so a plain `"command": "npx"` entry usually fails to start there.
- **Finds the config the same way as the Windows script.** It looks in `~/Library/Application Support/Claude-Data/claude_<id>/` and then `~/Library/Application Support/Claude/`; `--config-path` overrides the search.
- **Offers to quit Claude Desktop** before changing the config.
- **Merges the entry into the existing file**, keeping your other settings. It writes a `.bak` only once the existing file has parsed. If the file isn't valid JSON, it stops and changes nothing.

To undo, restore the `.bak` (or remove the entry), then `rm -rf ~/.xentara-mcp`.

**Manual setup**, if you'd rather not run the script. The example below is a *whole file*. Claude Desktop usually already has its own settings in this file, so don't paste the example inside them, which gives `{ {` and invalid JSON. Instead add only the `"mcpServers": { ... },` part directly after the file's first `{`, or just the `"xentara"` entry if `"mcpServers"` already exists:

```json
{
  "mcpServers": {
    "xentara": {
      "command": "npx",
      "args": ["mcp-remote@latest", "http://<host>:8090/mcp", "--allow-http", "--transport", "http-only"]
    }
  }
}
```

Pin the version instead of `@latest` once you know a good one works for you (`npm install -g mcp-remote@<version>` then use that binary's path as `command`), for the same reason the script does.

### Other stdio-based clients (Cursor, Windsurf, Zed, VS Code + Copilot, etc.)

These generally use the same `mcpServers: { "xentara": { "command": "php", "args": [...], "env": {...} } }` shape in their own config file — check that client's MCP documentation for the exact file location and key name, but the `command`/`args`/`env` values above are portable across all of them.

### ChatGPT / other remote-capable clients

ChatGPT's MCP connectors only accept **remote** servers over HTTPS. `http-server.php` is a real HTTP MCP server now, but it's plain HTTP, LAN-scoped, and has no authentication of its own beyond the `Host`-header allowlist — it's built for "a trusted machine on your own network," not "reachable from the public internet."

Making it reachable from ChatGPT would mean exposing it (directly, or via a tunnel like ngrok, which also requires bridging plain HTTP to HTTPS) past your firewall to anyone who finds the URL — including `xentara_write`, if enabled. **We don't recommend this without adding real authentication first** (e.g. a PSR-15 middleware checking a bearer token, passed to `StreamableHttpTransport`'s `middleware` array in `http-server.php`) and terminating real TLS in front of it. Treat "reachable from ChatGPT" as a bigger step than "reachable from Claude Desktop on the LAN," not an equivalent one.
