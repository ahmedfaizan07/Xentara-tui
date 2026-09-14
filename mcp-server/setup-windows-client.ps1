#Requires -Version 5.1
<#
.SYNOPSIS
    One-time setup for connecting Claude Desktop (Windows) to a remote Xentara
    MCP HTTP server, via the mcp-remote bridge.

.DESCRIPTION
    Encodes everything discovered the hard way getting this working once:
      - npm's cache/global-install dir under %LOCALAPPDATA% is a common target
        for antivirus/EDR real-time scanning on managed Windows machines,
        which corrupts package extraction (TAR_ENTRY_ERROR / MODULE_NOT_FOUND).
        This relocates both out of AppData BEFORE installing anything, rather
        than discovering the failure and fixing it after the fact.
      - Installs mcp-remote as a real global package (not via `npx ...@latest`,
        which re-resolves/re-extracts on every single launch — a much larger
        window for the same corruption, and slower to start every time).
      - Adds/updates the "xentara" entry in claude_desktop_config.json by
        parsing and re-serializing the existing JSON, so other configured
        MCP servers in that file are left untouched.
      - Uses the resolved mcp-remote.cmd's absolute path in the config, so it
        works regardless of whether the new install location ends up on
        Claude Desktop's own process PATH (a separate, already-running GUI
        app does not necessarily see a PATH change made after it started).

.PARAMETER ServerUrl
    The Xentara MCP HTTP server's URL, e.g. http://your-xentara-host.local:8090/mcp

.PARAMETER ServerName
    Key name for this server in claude_desktop_config.json. Default: xentara

.PARAMETER McpRemoteVersion
    Pinned mcp-remote version (avoids @latest's re-resolve-every-launch
    behavior). Update this if a newer version is needed later.

.PARAMETER InstallDir
    Where to relocate npm's cache and global-install prefix, out of AppData.

.EXAMPLE
    .\setup-windows-client.ps1 -ServerUrl "http://your-xentara-host.local:8090/mcp"

.EXAMPLE
    # Download just this one file (no git clone of the whole repo needed)
    # and run it in a single PowerShell session:
    irm https://raw.githubusercontent.com/ahmedfaizan07/Xentara-tui/main/mcp-server/setup-windows-client.ps1 -OutFile setup-windows-client.ps1
    powershell -ExecutionPolicy Bypass -File .\setup-windows-client.ps1 -ServerUrl "http://your-xentara-host.local:8090/mcp"
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$ServerUrl,

    [string]$ServerName = "xentara",

    [string]$McpRemoteVersion = "0.8.6",

    [string]$InstallDir = "C:\devtools"
)

$ErrorActionPreference = "Stop"

function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "OK: $msg" -ForegroundColor Green }
function Write-Warn2($msg) { Write-Host "WARN: $msg" -ForegroundColor Yellow }

# ── Check Node.js/npm are available ──────────────────────────────────────────
Write-Step "Checking for Node.js/npm..."
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    throw "npm not found. Install Node.js first: https://nodejs.org/ (LTS is fine), then re-run this script."
}
Write-Ok "npm found: $(npm --version)"

# ── Relocate npm's cache + global-install prefix out of AppData ─────────────
# Doing this unconditionally, before the first install, rather than only
# after a corrupted-extraction failure — avoids the whole class of problem.
$npmCacheDir  = Join-Path $InstallDir "npm-cache"
$npmPrefixDir = Join-Path $InstallDir "npm-global"

Write-Step "Relocating npm cache/prefix to $InstallDir (out of AppData)..."
New-Item -ItemType Directory -Force -Path $npmCacheDir  | Out-Null
New-Item -ItemType Directory -Force -Path $npmPrefixDir | Out-Null
npm config set cache $npmCacheDir
npm config set prefix $npmPrefixDir
Write-Ok "npm cache: $npmCacheDir"
Write-Ok "npm prefix: $npmPrefixDir"

# Make the new prefix visible to the CURRENT session (for the install below)
# and persist it on the User PATH so it's still there after this script ends
# and Claude Desktop is restarted, without needing admin rights.
$env:Path = "$npmPrefixDir;$env:Path"

$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($userPath -notlike "*$npmPrefixDir*") {
    Write-Step "Adding $npmPrefixDir to your User PATH (persists across restarts)..."
    [Environment]::SetEnvironmentVariable("Path", "$npmPrefixDir;$userPath", "User")
    Write-Ok "User PATH updated."
} else {
    Write-Ok "Already on User PATH."
}

# ── Install mcp-remote, pinned (not @latest — see script header) ────────────
Write-Step "Installing mcp-remote@$McpRemoteVersion..."
npm install -g "mcp-remote@$McpRemoteVersion"
if ($LASTEXITCODE -ne 0) {
    throw "npm install failed. If you see TAR_ENTRY_ERROR/EPERM/ENOENT errors above, that's antivirus/EDR interference even in the new location — check Windows Security > Virus & threat protection > Exclusions, or ask IT to exclude $InstallDir."
}

$mcpRemoteCmd = Join-Path $npmPrefixDir "mcp-remote.cmd"
if (-not (Test-Path $mcpRemoteCmd)) {
    throw "Install reported success but $mcpRemoteCmd is missing — something is still wrong with the npm install location."
}
Write-Ok "mcp-remote installed: $mcpRemoteCmd"

# ── Find (or create) claude_desktop_config.json ──────────────────────────────
$configPath = Join-Path $env:APPDATA "Claude\claude_desktop_config.json"
Write-Step "Locating Claude Desktop config: $configPath"
New-Item -ItemType Directory -Force -Path (Split-Path $configPath) | Out-Null

if (Test-Path $configPath) {
    $raw = Get-Content $configPath -Raw
    $config = if ([string]::IsNullOrWhiteSpace($raw)) { [PSCustomObject]@{} } else { $raw | ConvertFrom-Json }
} else {
    $config = [PSCustomObject]@{}
}

if (-not (Get-Member -InputObject $config -Name "mcpServers" -MemberType Properties)) {
    $config | Add-Member -MemberType NoteProperty -Name "mcpServers" -Value ([PSCustomObject]@{})
}

$serverEntry = [PSCustomObject]@{
    command = $mcpRemoteCmd
    args    = @($ServerUrl, "--allow-http", "--transport", "http-only")
}

if (Get-Member -InputObject $config.mcpServers -Name $ServerName -MemberType Properties) {
    $config.mcpServers.$ServerName = $serverEntry
    Write-Ok "Updated existing '$ServerName' entry (other servers in the file are untouched)."
} else {
    $config.mcpServers | Add-Member -MemberType NoteProperty -Name $ServerName -Value $serverEntry
    Write-Ok "Added new '$ServerName' entry (other servers in the file are untouched)."
}

# Back up the previous config once, so a bad merge is trivially reversible.
if (Test-Path $configPath) {
    Copy-Item $configPath "$configPath.bak" -Force
    Write-Ok "Backed up previous config to $configPath.bak"
}

$config | ConvertTo-Json -Depth 10 | Set-Content -Path $configPath -Encoding UTF8
Write-Ok "Wrote: $configPath"

Write-Host ""
Write-Host "Done. Fully quit Claude Desktop (system tray -> right-click -> Quit, not just" -ForegroundColor Green
Write-Host "closing the window) and reopen it to pick up the new '$ServerName' server." -ForegroundColor Green
