# psmux-wt-sync

Syncs [psmux](https://github.com/psmux/psmux) windows to Windows Terminal tabs in real time.

Each psmux window maps to a WT tab. When you create, rename, or close a psmux window, the corresponding WT tab is created, renamed, or closed automatically.

## Requirements

- [psmux](https://github.com/psmux/psmux) on PATH
- [PPM](https://github.com/psmux/ppm) (Psmux Plugin Manager)
- Windows Terminal with `wt` on PATH

### Full sync (recommended)

For rename and close support, install the patched `wt` build from
[tobiowo/wt-psmux](https://github.com/tobiowo/wt-psmux/releases).
Drop `wt.exe` and `WindowsTerminal.exe` into your Windows Terminal installation directory.

### Fallback (unpatched wt)

Without the patched build, new psmux windows will still open a WT tab — but
renaming or closing psmux windows won't be reflected in WT. A warning is shown
on load.

## Installation

Add to `~/.psmux.conf`:

```tmux
set -g @plugin 'tobiowo/psmux-wt-sync'
```

Then press `prefix + I` to install via PPM.

## Options

```tmux
# Which Windows Terminal window to sync tabs in (default: 0 = current window)
set -g @wt-sync-window 0
```

## How it works

1. On `after-new-session`: marks the session as new (so the daemon creates WT tabs)
2. On `client-attached`: starts a background PowerShell daemon that attaches to
   psmux control mode (`psmux -CC`) and streams window events
3. On `client-detached`: stops the daemon
4. The daemon handles `%window-add`, `%window-renamed`, and `%window-close`
   events, calling `wt nt`, `wt rename-tab`, and `wt close-tab` accordingly

## Manual usage (without PPM)

```powershell
# Source the plugin manually in your psmux.conf:
run-shell 'pwsh -NoProfile -File "C:/path/to/psmux-wt-sync/psmux-wt-sync.ps1"'
```
