#!/usr/bin/env pwsh
# Called by the client-attached hook.
# Starts the sync daemon for this session if it isn't already running.
param(
    [string]$Session   = '',
    [int]   $WtWindow  = 0,
    [string]$PluginDir = $PSScriptRoot
)

if (-not $Session) {
    $Session = (& psmux display-message -p '#{session_name}' 2>&1 | Out-String).Trim()
}

$pidFile       = "$env:TEMP\psmux-wt-sync-$Session.pid"
$createTabsFile = "$env:TEMP\psmux-wt-sync-$Session.new"

# Bail out if a daemon for this session is already running.
if (Test-Path $pidFile) {
    $existingPid = [int](Get-Content $pidFile -ErrorAction SilentlyContinue)
    if ($existingPid -and (Get-Process -Id $existingPid -ErrorAction SilentlyContinue)) {
        exit 0
    }
    Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
}

$daemonScript = (Join-Path $PluginDir 'scripts/daemon.ps1') -replace '\\', '/'

$daemonArgs = @(
    '-NoProfile', '-File', $daemonScript,
    '-Session', $Session,
    '-WtWindow', $WtWindow
)

if (Test-Path $createTabsFile) {
    $daemonArgs += '-CreateTabs'
    Remove-Item $createTabsFile -Force -ErrorAction SilentlyContinue
}

$proc = Start-Process pwsh -ArgumentList $daemonArgs -PassThru -WindowStyle Hidden
Set-Content -Path $pidFile -Value $proc.Id
