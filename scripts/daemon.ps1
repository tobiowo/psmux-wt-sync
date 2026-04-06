#!/usr/bin/env pwsh
# Sync daemon: reads psmux control-mode events and mirrors them to WT tabs.
param(
    [string]$Session    = '',
    [int]   $WtWindow   = 0,
    [switch]$CreateTabs
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Detect wt capabilities
# ---------------------------------------------------------------------------

function Test-BinaryContains([string]$Path, [string]$Pattern) {
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $text  = [System.Text.Encoding]::Latin1.GetString($bytes)
        return $text.Contains($Pattern)
    } catch { return $false }
}

$wtCmd = Get-Command wt -ErrorAction SilentlyContinue
$hasRenameTab = $false
$hasCloseTab  = $false

if ($wtCmd) {
    $wtDir       = Split-Path $wtCmd.Source
    $termAppPath = Join-Path $wtDir 'TerminalApp.dll'
    if (-not (Test-Path $termAppPath)) {
        $termAppPath = Join-Path $wtDir 'WindowsTerminal.exe'
    }
    if (Test-Path $termAppPath) {
        $hasRenameTab = Test-BinaryContains $termAppPath 'rename-tab'
        $hasCloseTab  = Test-BinaryContains $termAppPath 'close-tab'
    }
}

Write-Host "psmux-wt-sync daemon: wt capabilities: rename-tab=$hasRenameTab, close-tab=$hasCloseTab"

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

# Ordered list of psmux window IDs. Position == 0-based WT tab index.
$windowOrder = [System.Collections.Generic.List[string]]::new()

# Window IDs added but not yet named (waiting for first %window-renamed).
$pendingAdds = [System.Collections.Generic.HashSet[string]]::new()

# ---------------------------------------------------------------------------
# WT helpers
# ---------------------------------------------------------------------------

function Invoke-Wt([string[]]$WtArgs) {
    & wt -w $WtWindow @WtArgs
}

function Open-WtTab([string]$Title) {
    $tabArgs = @('nt', '--suppressApplicationTitle')
    if ($Title) { $tabArgs += @('--title', $Title) }
    Invoke-Wt $tabArgs
}

function Close-WtTab([int]$Index) {
    if (-not $hasCloseTab) {
        Write-Host "  wt:    (close-tab not available; tab $Index left open)"
        return
    }
    Invoke-Wt @('close-tab', '-t', $Index.ToString())
}

function Rename-WtTab([int]$Index, [string]$Title) {
    if (-not $hasRenameTab) {
        Write-Host "  wt:    (rename-tab not available; tab $Index not renamed to '$Title')"
        return
    }
    Invoke-Wt @('rename-tab', '-t', $Index.ToString(), $Title)
}

# ---------------------------------------------------------------------------
# Event handlers
# ---------------------------------------------------------------------------

function On-WindowAdd([string]$Id) {
    $null = $pendingAdds.Add($Id)
    Write-Host "  psmux: window-add $Id (waiting for name)"
}

function On-WindowRenamed([string]$Id, [string]$Name) {
    if ($pendingAdds.Contains($Id)) {
        $null = $pendingAdds.Remove($Id)
        $index = $windowOrder.Count
        $windowOrder.Add($Id)
        Open-WtTab $Name
        Write-Host "  wt:    opened tab $index for $Id ('$Name')"
    } else {
        $index = $windowOrder.IndexOf($Id)
        if ($index -lt 0) { Write-Warning "rename: unknown window $Id"; return }
        Rename-WtTab $index $Name
        Write-Host "  wt:    renamed tab $index for $Id to '$Name'"
    }
}

function On-WindowClose([string]$Id) {
    if ($pendingAdds.Contains($Id)) {
        $null = $pendingAdds.Remove($Id)
        Write-Host "  psmux: window-close $Id (was pending, no tab to close)"
        return
    }
    $index = $windowOrder.IndexOf($Id)
    if ($index -lt 0) { Write-Warning "close: unknown window $Id"; return }
    $windowOrder.RemoveAt($index)
    Close-WtTab $index
    Write-Host "  wt:    closed tab $index for $Id"
}

# ---------------------------------------------------------------------------
# Startup: build initial window map
# ---------------------------------------------------------------------------

function Initialize-WindowMap {
    $listArgs = @('list-windows', '-F', '#{window_id} #{window_name}')
    if ($Session) { $listArgs = @('-t', $Session) + $listArgs }

    $lines = & psmux @listArgs 2>&1
    $windows = @()
    foreach ($line in $lines) {
        if ($line -match '^(@\d+)\s+(.*)$') {
            $windows += [pscustomobject]@{ Id = $Matches[1]; Name = $Matches[2] }
        }
    }

    if ($windows.Count -eq 0) {
        Write-Host "No existing psmux windows found."
        return
    }

    if ($CreateTabs) {
        Write-Host "Creating $($windows.Count) WT tab(s) for existing psmux windows..."
        foreach ($w in $windows) {
            $index = $windowOrder.Count
            $windowOrder.Add($w.Id)
            Open-WtTab $w.Name
            Write-Host "  wt:    opened tab $index for $($w.Id) ('$($w.Name)')"
        }
    } else {
        Write-Host "Mapping $($windows.Count) existing psmux window(s) to WT tabs:"
        foreach ($w in $windows) {
            $index = $windowOrder.Count
            $windowOrder.Add($w.Id)
            Write-Host "  tab $index <- $($w.Id) ('$($w.Name)')"
        }
    }
}

# ---------------------------------------------------------------------------
# Main: attach to control mode and parse events
# ---------------------------------------------------------------------------

Initialize-WindowMap

Write-Host ""
Write-Host "Attaching to psmux control mode ($($windowOrder.Count) window(s) mapped)..."
Write-Host ""

if ($Session) {
    $ccArgs = @('-CC', 'attach-session', '-t', $Session)
} else {
    $ccArgs = @('-CC')
}

$startInfo = [System.Diagnostics.ProcessStartInfo]::new()
$startInfo.FileName               = 'psmux'
$startInfo.Arguments              = $ccArgs -join ' '
$startInfo.RedirectStandardOutput = $true
$startInfo.RedirectStandardInput  = $true
$startInfo.UseShellExecute        = $false

$proc = [System.Diagnostics.Process]::new()
$proc.StartInfo = $startInfo
$null = $proc.Start()

$null = Register-EngineEvent PowerShell.Exiting -Action { $proc.Kill() }
try {
    [Console]::CancelKeyPress += { param($s, $e) $e.Cancel = $true; $proc.Kill() }
} catch {}

try {
    while (-not $proc.StandardOutput.EndOfStream) {
        $line = $proc.StandardOutput.ReadLine()
        if (-not $line) { continue }

        switch -Regex ($line) {
            '^%window-add (@\d+)$'         { On-WindowAdd    $Matches[1] }
            '^%window-close (@\d+)$'       { On-WindowClose  $Matches[1] }
            '^%window-renamed (@\d+) (.+)$' { On-WindowRenamed $Matches[1] $Matches[2] }
            default { }
        }
    }
} finally {
    if (-not $proc.HasExited) { $proc.Kill() }
    Write-Host "psmux control mode disconnected."
}
