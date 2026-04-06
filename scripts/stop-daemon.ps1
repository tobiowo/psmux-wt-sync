#!/usr/bin/env pwsh
# Called by the client-detached hook.
# Kills the sync daemon for this session.
param([string]$Session = '')

if (-not $Session) {
    $Session = (& psmux display-message -p '#{session_name}' 2>&1 | Out-String).Trim()
}

$pidFile = "$env:TEMP\psmux-wt-sync-$Session.pid"

if (Test-Path $pidFile) {
    $existingPid = [int](Get-Content $pidFile -ErrorAction SilentlyContinue)
    if ($existingPid) {
        Stop-Process -Id $existingPid -Force -ErrorAction SilentlyContinue
    }
    Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
}
