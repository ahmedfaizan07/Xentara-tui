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

**`XENTARA_MCP_ALLOWED_HOSTS` is required beyond localhost.** The SDK's DNS-rebinding protection rejects any request whose `Host` header isn't on this list (default: localhost only), and a request relayed from another machine carries *this* server's own hostname/IP in that header, not `localhost`. Comma-separated if you need more than one (e.g. an IP and a hostname your DNS resolves).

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
powershell -ExecutionPolicy Bypass -File .\setup-windows-client.ps1 -ServerUrl "http://<server-ip>:8090/mcp"
```

Replace `<server-ip>` with the IP address of the machine running `http-server.php` (it must be in `XENTARA_MCP_ALLOWED_HOSTS`; `install.sh --with-mcp-http` adds it for you).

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

### ChatGPT, via OpenAI's Secure MCP Tunnel

ChatGPT can't reach a server on your LAN directly. OpenAI's **Secure MCP Tunnel** bridges that gap without opening any inbound port: a small program, `tunnel-client`, runs inside your network, connects **out** to OpenAI over HTTPS, and forwards ChatGPT's MCP requests to `http-server.php`.

Official docs: [Secure MCP Tunnels guide](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels) · [tunnel-client on GitHub](https://github.com/openai/tunnel-client) ([onboarding](https://github.com/openai/tunnel-client/blob/master/docs/onboarding.md), [configuration](https://github.com/openai/tunnel-client/blob/master/docs/configuration.md), [systemd deployment](https://github.com/openai/tunnel-client/blob/master/docs/deployment/systemd-vm.md)). Follow those if anything below has changed; this section was checked against tunnel-client **v0.0.23**.

**Read this first: security.** `http-server.php` has no authentication of its own. Through the tunnel, anyone who can use the ChatGPT connector can call every tool it exposes, and text stored in Xentara (element names, string values) reaches the model unfiltered. So:

- Keep **`XENTARA_MCP_ALLOW_WRITE=0`** (the default) for a server ChatGPT uses. ChatGPT asks for confirmation before write tools, but a read-only server can't change anything at all.
- Choose **who can use the connector** deliberately in ChatGPT; that's your access control. (Which users of a workspace can see it depends on your ChatGPT workspace settings; check them.)
- The tunnel doesn't add authentication between ChatGPT and this server. ChatGPT offers OAuth or "No authentication" for the connector; this server supports only the latter.

**What you need:**

- An OpenAI Platform organization with access to **Tunnels**, linked to the ChatGPT workspace that will use it.
- The MCP HTTP service running: `./install.sh --with-mcp-http`, then `xentara-mcp-info` shows the server URL (e.g. `http://192.168.1.50:8090/mcp`) and should say *"answering MCP requests"*.
- A Linux machine for `tunnel-client` that can reach that URL and make outbound HTTPS connections to `api.openai.com:443`. The Xentara machine itself is fine.

**1. Create the tunnel and a key** (in the browser)

1. At [platform.openai.com/settings/organization/tunnels](https://platform.openai.com/settings/organization/tunnels), create a tunnel, associate it with your ChatGPT workspace, and copy its id (`tunnel_…`).
2. Create an API key (`sk-…`) at [platform.openai.com/settings/organization/api-keys](https://platform.openai.com/settings/organization/api-keys) whose permissions include **Tunnels: Read + Use**. Use a normal key for this, not an admin key: it stays on the server.

**2. Install `tunnel-client`** (on the Linux machine)

Download the plain client build for your CPU from [the releases page](https://github.com/openai/tunnel-client/releases/latest) together with `SHA256SUMS.txt`, check it, and install it. For v0.0.23 on a 64-bit Intel/AMD machine (use `linux-arm64` on ARM, e.g. a Raspberry Pi):

```bash
v=v0.0.23; zip=tunnel-client-$v-linux-amd64.zip
curl -fLO https://github.com/openai/tunnel-client/releases/download/$v/$zip
curl -fLO https://github.com/openai/tunnel-client/releases/download/$v/SHA256SUMS.txt
sha256sum -c SHA256SUMS.txt --ignore-missing      # must print: <zip>: OK
mkdir tunnel-client-$v && unzip -q $zip -d tunnel-client-$v
sudo install -m 0755 "$(find tunnel-client-$v -type f -name tunnel-client | head -1)" /usr/local/bin/tunnel-client
tunnel-client --version
```

The releases page also has `runtime` and `runtime-cloudflared` builds; you don't need those to forward to an HTTP MCP server. For signature checks with `gh attestation verify`, see [Validate a downloaded release](https://github.com/openai/tunnel-client#validate-a-downloaded-release).

**3. Create a profile pointing at the MCP server**

Use the server URL from `xentara-mcp-info` exactly. Its host (the IP) is already on the server's allowed-hosts list, and the tunnel sends it as the `Host` header.

```bash
tunnel-client init --sample sample_mcp_remote_no_auth --profile xentara-http \
  --tunnel-id tunnel_PASTE_YOUR_ID --mcp-server-url http://192.168.1.50:8090/mcp
```

This writes `~/.config/tunnel-client/xentara-http.yaml`. The profile reads the key from the `CONTROL_PLANE_API_KEY` environment variable, so put the key in a file only you can read:

```bash
install -m 600 /dev/null ~/.config/tunnel-client/xentara.env
echo 'CONTROL_PLANE_API_KEY=sk-PASTE_YOUR_KEY' > ~/.config/tunnel-client/xentara.env
```

Check everything, then try it in the foreground:

```bash
set -a; . ~/.config/tunnel-client/xentara.env; set +a
tunnel-client doctor --profile xentara-http --explain    # fix anything it reports
tunnel-client run --profile xentara-http                 # Ctrl+C once step 5 works
```

**4. Run it as a service** (starts at boot, restarts if it exits)

Create `/etc/systemd/system/tunnel-client-xentara.service`, replacing `YOUR_USER` with the account that owns `~/.config/tunnel-client`:

```ini
[Unit]
Description=OpenAI tunnel client for the Xentara MCP server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=YOUR_USER
EnvironmentFile=/home/YOUR_USER/.config/tunnel-client/xentara.env
ExecStart=/usr/local/bin/tunnel-client run --profile xentara-http
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now tunnel-client-xentara
curl -fsS http://127.0.0.1:8080/readyz && echo ready      # the tunnel's health check
```

`Restart=always` restarts the client only if it exits. If `/readyz` fails while it keeps running, check `journalctl -u tunnel-client-xentara`.

**5. Add the connector in ChatGPT**

While the tunnel is running: in ChatGPT, open [chatgpt.com/plugins](https://chatgpt.com/plugins) → **+** → **Add custom MCP server**, choose Connection **Tunnel** and your tunnel, Authentication **No authentication**, accept the warning, and create it. Then ask: *"What Xentara version is running?"*

**If it doesn't work:**

- `tunnel-client doctor --profile xentara-http --explain` explains most problems.
- `/readyz` says **`oauth discovery failed`**: the MCP server is from before this guide existed and answers the tunnel's OAuth probes (`/.well-known/…`) with `405` instead of `404`. Update the checkout and re-run `./install.sh --with-mcp-http`.
- On the MCP server, `xentara-mcp-info` must say *"answering MCP requests"*. If it says *"rejects … (HTTP 403)"*, the host in the tunnel's `--mcp-server-url` isn't on the allowed-hosts list: use the URL `xentara-mcp-info` prints, or add that host as it describes.
- Run `curl http://192.168.1.50:8090/mcp` (your URL) from the tunnel machine. Any HTTP answer means the network path works; a timeout means a firewall is in the way.

Not covered here, because the docs leave it to your OpenAI account setup: which ChatGPT plans include tunnels, and workspace-level permissions or Lockdown settings that may restrict custom connectors.
