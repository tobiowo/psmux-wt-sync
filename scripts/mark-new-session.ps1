#!/usr/bin/env pwsh
# Called by the after-new-session hook.
# Drops a marker file so start-daemon.ps1 knows to pass -CreateTabs.
param([string]$Session)

$null | Set-Content -Path "$env:TEMP\psmux-wt-sync-$Session.new" -Force
