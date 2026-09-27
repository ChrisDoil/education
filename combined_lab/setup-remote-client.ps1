# setup-remote-client.ps1 -- CLIENT side of remote desktop access.
#
# Run this on the machine that will VIEW the Victus desktop (the one away from
# the house). It installs Tailscale and Moonlight, joins the tailnet with a
# pre-authorized key, and prints the pairing steps.
#
# This script is meant to be handed to someone else to run. It deliberately
# does NOT require the tailnet owner's account credentials -- the auth key
# below carries the authorization instead. See `remote_access.md` Phase C.
#
# BEFORE SENDING: replace the AuthKey placeholder, or pass it at runtime:
#   .\setup-remote-client.ps1 -AuthKey 'tskey-auth-...'
#
# Run in an ADMINISTRATOR PowerShell:
#   Set-ExecutionPolicy -Scope Process Bypass -Force   # if scripts are blocked
#   .\setup-remote-client.ps1 -AuthKey 'tskey-auth-...'
#
# Safe to re-run: installs are skipped if already present, and re-joining an
# already-joined tailnet is a no-op.

[CmdletBinding()]
param(
    # Pre-authorized Tailscale auth key. Generate at
    # https://login.tailscale.com/admin/settings/keys -- see remote_access.md
    # for the recommended settings (expiry, tag, NOT reusable, NOT ephemeral).
    [string]$AuthKey = 'tskey-auth-kwDaSZvRCP11CNTRL-MPH1kp7AxJUbqBJLiQWfKU1LYrxSUSzf',

    # The host's MagicDNS name or 100.x address. Printed by `tailscale ip -4`
    # on the Victus.
    [string]$HostName = 'dantes.tailae5dfd.ts.net'
)

$ErrorActionPreference = 'Stop'

function Test-Admin {
    ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()
    ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
if (-not (Test-Admin)) { throw 'Run this from an Administrator PowerShell (winget installs need it).' }

if ($AuthKey -eq 'PASTE-AUTH-KEY-HERE') {
    throw 'No auth key. Re-run as: .\setup-remote-client.ps1 -AuthKey ''tskey-auth-...'''
}

function Install-IfMissing {
    param([string]$Id, [string]$Label, [string]$ProbeCmd)
    Write-Host "==> $Label"
    if ($ProbeCmd -and (Get-Command $ProbeCmd -ErrorAction SilentlyContinue)) {
        Write-Host '    already installed'; return
    }
    $installed = winget list --exact --id $Id 2>$null | Select-String -SimpleMatch $Id
    if ($installed) { Write-Host '    already installed'; return }
    winget install --exact --id $Id --silent --accept-source-agreements --accept-package-agreements
    # winget updates PATH for new shells only; pick it up in this one
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
}

Install-IfMissing -Id 'Tailscale.Tailscale' -Label 'Tailscale' -ProbeCmd 'tailscale'
Install-IfMissing -Id 'MoonlightGameStreamingProject.Moonlight' -Label 'Moonlight' -ProbeCmd ''

if (-not (Get-Command tailscale -ErrorAction SilentlyContinue)) {
    throw 'Tailscale installed but not on PATH yet -- open a new admin PowerShell and re-run.'
}

Write-Host '==> joining the tailnet'
# --unattended keeps the tunnel up across logout/reboot. Without it the link
# silently dies the moment the user signs out, which looks like a host failure.
tailscale up --authkey $AuthKey --unattended --accept-routes
Start-Sleep -Seconds 3

Write-Host '==> verifying'
tailscale status
$myIp = (tailscale ip -4 2>$null | Select-Object -First 1)
Write-Host "    this machine on the tailnet: $myIp"

if ($HostName -ne 'PASTE-HOST-NAME-HERE') {
    Write-Host "==> path to the host ($HostName)"
    # `tailscale ping` reports whether the path is direct or via a DERP relay.
    # Relayed works but is bandwidth-limited and will stutter on 1080p60.
    tailscale ping -c 4 $HostName
    Write-Host ''
    Write-Host 'If that says "via DERP", the stream will be relayed and may stutter.'
    Write-Host 'It usually settles to direct within a minute -- re-run to re-check.'
}

Write-Host ''
Write-Host '================ REMAINING STEPS (manual, in Moonlight) ================'
Write-Host '1. Open Moonlight.'
Write-Host '2. Click the "+" (Add Host) button and type the host address:'
Write-Host "       $HostName"
Write-Host '   Do NOT wait for it to appear on its own. Auto-discovery uses mDNS,'
Write-Host '   and Tailscale does not carry broadcast traffic, so the host will'
Write-Host '   never show up by itself. It must be added by name/address.'
Write-Host '3. Click the host. Moonlight shows a 4-digit PIN.'
Write-Host '4. Send that PIN to the tailnet owner -- they enter it in Sunshine.'
Write-Host '5. Once paired, pick "Desktop" to start the stream.'
Write-Host ''
Write-Host 'Suggested stream settings (Moonlight -> gear icon):'
Write-Host '   1080p, 60 fps, ~20 Mbps bitrate, HEVC (H.265).'
Write-Host '   Drop the bitrate first if you see stutter or dropped frames.'
Write-Host '======================================================================='
