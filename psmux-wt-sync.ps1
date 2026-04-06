#!/usr/bin/env pwsh
# psmux-wt-sync — sync psmux windows to Windows Terminal tabs
#
# Install via PPM:
#   set -g @plugin 'tobiowo/psmux-wt-sync'
#
# Options (set in ~/.psmux.conf before the plugin line):
#   set -g @wt-sync-window 0     # WT window ID to manage (default: 0)

$ErrorActionPreference = 'Continue'

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

function Get-PsmuxBin {
    foreach ($n in @('psmux', 'pmux', 'tmux')) {
        $b = Get-Command $n -ErrorAction SilentlyContinue
        if ($b) { return $b.Source }
    }
    return 'psmux'
}

function Get-PsmuxOption([string]$Name, [string]$Default) {
    $val = (& $PSMUX show-options -g -v $Name 2>&1 | Out-String).Trim()
    if ($val -and $val -notmatch 'unknown option|invalid') { return $val }
    return $Default
}

# Scan a binary file for an ASCII string without loading the whole file into a
# string object (Latin-1 maps bytes 1:1 to Unicode code points, so ASCII
# substrings in binaries are findable with a plain Contains() call).
function Test-BinaryContains([string]$Path, [string]$Pattern) {
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $text  = [System.Text.Encoding]::Latin1.GetString($bytes)
        return $text.Contains($Pattern)
    } catch { return $false }
}

# ---------------------------------------------------------------------------
# Detect wt and capabilities
# ---------------------------------------------------------------------------

$PSMUX = Get-PsmuxBin

$wtCmd = Get-Command wt -ErrorAction SilentlyContinue
if (-not $wtCmd) {
    Write-Host "psmux-wt-sync: 'wt' not found on PATH — plugin disabled" -ForegroundColor Yellow
    return
}

# Look for TerminalApp.dll (or WindowsTerminal.exe) alongside wt.exe to check
# whether the patched build is installed.
$wtDir          = Split-Path $wtCmd.Source
$termAppPath    = Join-Path $wtDir 'TerminalApp.dll'
if (-not (Test-Path $termAppPath)) {
    $termAppPath = Join-Path $wtDir 'WindowsTerminal.exe'
}

$hasRenameTab = $false
$hasCloseTab  = $false
if (Test-Path $termAppPath) {
    $hasRenameTab = Test-BinaryContains $termAppPath 'rename-tab'
    $hasCloseTab  = Test-BinaryContains $termAppPath 'close-tab'
}

if (-not $hasRenameTab -or -not $hasCloseTab) {
    Write-Host "psmux-wt-sync: unpatched wt — tab creation only; rename/close unavailable" -ForegroundColor Yellow
    Write-Host "psmux-wt-sync: install wt-psmux for full sync: https://github.com/tobiowo/wt-psmux/releases" -ForegroundColor DarkGray
}

# ---------------------------------------------------------------------------
# Read options and build forward-slash script paths (backslashes stripped by psmux)
# ---------------------------------------------------------------------------

$wtWindow   = Get-PsmuxOption '@wt-sync-window' '0'
$PLUGIN_DIR = $PSScriptRoot  -replace '\\', '/'
$SCRIPTS    = "$PLUGIN_DIR/scripts"

$markScript  = "$SCRIPTS/mark-new-session.ps1"
$startScript = "$SCRIPTS/start-daemon.ps1"
$stopScript  = "$SCRIPTS/stop-daemon.ps1"

# ---------------------------------------------------------------------------
# Register hooks
# ---------------------------------------------------------------------------

# Mark newly created sessions so the daemon knows to open WT tabs.
& $PSMUX set-hook -g after-new-session `
    "run-shell 'pwsh -NoProfile -File \"$markScript\" -Session \"#{session_name}\"'" `
    2>&1 | Out-Null

# Start sync daemon when a client attaches.
& $PSMUX set-hook -g client-attached `
    "run-shell 'pwsh -NoProfile -File \"$startScript\" -Session \"#{session_name}\" -WtWindow $wtWindow -PluginDir \"$PLUGIN_DIR\"'" `
    2>&1 | Out-Null

# Stop sync daemon when the last client detaches.
& $PSMUX set-hook -g client-detached `
    "run-shell 'pwsh -NoProfile -File \"$stopScript\" -Session \"#{session_name}\"'" `
    2>&1 | Out-Null

Write-Host "psmux-wt-sync: loaded (rename-tab=$hasRenameTab, close-tab=$hasCloseTab, wt-window=$wtWindow)" -ForegroundColor DarkGray
