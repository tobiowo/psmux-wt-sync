#!/usr/bin/env pwsh
# Called by the after-new-session hook.
# Drops a marker file so start-daemon.ps1 knows to pass -CreateTabs.
param([string]$Session = '')

if (-not $Session) {
    $Session = (& psmux display-message -p '#{session_name}' 2>&1 | Out-String).Trim()
}
$null | Set-Content -Path "$env:TEMP\psmux-wt-sync-$Session.new" -Force
