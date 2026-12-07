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
        which re-resolves/re-extracts on every single launch - a much larger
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

.PARAMETER ConfigPath
    Full path to claude_desktop_config.json. Normally found automatically;
    pass it if the script picks the wrong file. In Claude Desktop,
    Settings > Extensions > Manage opens the folder that contains it.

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

    [string]$InstallDir = "C:\devtools",

    [string]$ConfigPath
)

$ErrorActionPreference = "Stop"

function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "OK: $msg" -ForegroundColor Green }
function Write-Warn2($msg) { Write-Host "WARN: $msg" -ForegroundColor Yellow }

# -- Check Node.js/npm are available ------------------------------------------
Write-Step "Checking for Node.js/npm..."
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    throw "npm not found. Install Node.js first: https://nodejs.org/ (LTS is fine), then re-run this script."
}
Write-Ok "npm found: $(npm --version)"

# -- Relocate npm's cache + global-install prefix out of AppData -------------
# Doing this unconditionally, before the first install, rather than only
# after a corrupted-extraction failure - avoids the whole class of problem.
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

# -- Install mcp-remote, pinned (not @latest - see script header) ------------
Write-Step "Installing mcp-remote@$McpRemoteVersion..."
npm install -g "mcp-remote@$McpRemoteVersion"
if ($LASTEXITCODE -ne 0) {
    throw "npm install failed. If you see TAR_ENTRY_ERROR/EPERM/ENOENT errors above, that's antivirus/EDR interference even in the new location - check Windows Security > Virus & threat protection > Exclusions, or ask IT to exclude $InstallDir."
}

$mcpRemoteCmd = Join-Path $npmPrefixDir "mcp-remote.cmd"
if (-not (Test-Path $mcpRemoteCmd)) {
    throw "Install reported success but $mcpRemoteCmd is missing - something is still wrong with the npm install location."
}
Write-Ok "mcp-remote installed: $mcpRemoteCmd"

# -- Find claude_desktop_config.json ------------------------------------------
# Its location differs between Claude Desktop versions/installers: newer ones
# keep it per account under %LOCALAPPDATA%\Claude-Data\claude_<id>\, older ones
# under %APPDATA%\Claude\, Microsoft Store (MSIX) installs under Packages\.
# Writing to a location Claude Desktop doesn't read is a silent no-op, so look
# in all of them. Newest location style wins (a leftover %APPDATA% file, e.g.
# from an older run of this script, must not beat the real one); within it,
# the most recently modified file - Claude Desktop rewrites its active config
# whenever its own settings change (e.g. one folder per signed-in account).
Write-Step "Locating Claude Desktop config..."
if ($ConfigPath) {
    if (-not (Test-Path $ConfigPath)) { throw "-ConfigPath not found: $ConfigPath" }
    $configPath = (Resolve-Path $ConfigPath).Path
} else {
    $locations = @(
        (Join-Path $env:LOCALAPPDATA "Claude-Data\*\claude_desktop_config.json"),
        (Join-Path $env:LOCALAPPDATA "Packages\Claude_*\LocalCache\Roaming\Claude\claude_desktop_config.json"),
        (Join-Path $env:APPDATA "Claude\claude_desktop_config.json")
    )
    $candidates = @()
    foreach ($loc in $locations) {
        $candidates += @(Get-ChildItem -Path $loc -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    }

    if ($candidates.Count -eq 0) {
        throw ("No claude_desktop_config.json found. Start Claude Desktop once so it creates one, then re-run. " +
               "Or open Claude Desktop > Settings > Extensions > Manage (it opens the folder with the file) " +
               "and re-run with -ConfigPath `"<that folder>\claude_desktop_config.json`".")
    }
    $configPath = $candidates[0].FullName
    if ($candidates.Count -gt 1) {
        Write-Warn2 "Found $($candidates.Count) config files; using the first (newest location, most recently modified):"
        $candidates | ForEach-Object { Write-Host "      $($_.LastWriteTime)  $($_.FullName)" }
        Write-Warn2 "If that's the wrong one, re-run with -ConfigPath `"<path>`" (Claude Desktop > Settings > Extensions > Manage opens the right folder)."
    }
}
Write-Ok "Config: $configPath"

# Claude Desktop rewrites this file while running, which can overwrite the
# entry added below - so it has to be closed first.
while (Get-Process -Name "Claude" -ErrorAction SilentlyContinue) {
    Write-Warn2 "Claude Desktop is running. Fully quit it (system tray -> right-click -> Quit), then press Enter."
    Read-Host | Out-Null
}

if (Test-Path $configPath) {
    $raw = Get-Content $configPath -Raw -Encoding UTF8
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

# -Depth 100 (the max): the default/low depths silently flatten deeper parts of
# Claude Desktop's own settings into strings. Written as UTF-8 WITHOUT a BOM:
# PowerShell 5.1's Set-Content -Encoding UTF8 adds one, which JSON parsers can reject.
$json = $config | ConvertTo-Json -Depth 100
[System.IO.File]::WriteAllText($configPath, $json, (New-Object System.Text.UTF8Encoding $false))
Write-Ok "Wrote: $configPath"

Write-Host ""
Write-Host "Done. Start Claude Desktop again to pick up the new '$ServerName' server." -ForegroundColor Green
