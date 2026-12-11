# setup-remote-host.ps1 -- HOST side of remote desktop access.
#
# Run this on the Victus (the machine whose screen will be viewed). It installs
# Tailscale and Sunshine, keeps the machine awake, and prints what still needs
# a human. The viewing machine runs `setup-remote-client.ps1` instead.
#
# Why Sunshine and not RDP: this is Windows 11 Home, which has no RDP *server*
# (Home can only be an RDP client). Sunshine also encodes on the RTX 4070's
# NVENC, which matters because the use case is full-motion video -- CPU-encoded
# tools (VNC, RustDesk, AnyDesk) smear on moving picture.
#
# Run in an ADMINISTRATOR PowerShell:
#   Set-ExecutionPolicy -Scope Process Bypass -Force   # if scripts are blocked
#   .\setup-remote-host.ps1
#
# Safe to re-run. See `remote_access.md` for the full procedure and the
# verification steps that actually prove it works from away.

[CmdletBinding()]
param(
    # Advertise a route to the HDHomeRun so remote devices can use the native
    # HDHomeRun app instead of screen sharing (remote_access.md Phase E).
    # A /32 exposes ONLY the tuner, not the rest of the LAN.
    [string]$AdvertiseTuner = '192.168.5.56/32',

    # Skip the route advertisement entirely.
    [switch]$NoTunerRoute,

    # Skip the sleep/power changes.
    [switch]$NoPowerChanges
)

$ErrorActionPreference = 'Stop'

function Test-Admin {
    ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()
    ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
if (-not (Test-Admin)) { throw 'Run this from an Administrator PowerShell (winget installs need it).' }

function Install-IfMissing {
    param([string]$Id, [string]$Label)
    Write-Host "==> $Label"
    $installed = winget list --exact --id $Id 2>$null | Select-String -SimpleMatch $Id
    if ($installed) { Write-Host '    already installed'; return }
    winget install --exact --id $Id --silent --accept-source-agreements --accept-package-agreements
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
}

Install-IfMissing -Id 'Tailscale.Tailscale'  -Label 'Tailscale'
Install-IfMissing -Id 'LizardByte.Sunshine'  -Label 'Sunshine'

if (-not (Get-Command tailscale -ErrorAction SilentlyContinue)) {
    throw 'Tailscale installed but not on PATH yet -- open a new admin PowerShell and re-run.'
}

Write-Host '==> bringing up Tailscale'
# --unattended is the important one: without it the tunnel drops at logout and
# the host becomes unreachable exactly when nobody is there to fix it.
$tsArgs = @('up', '--unattended')
if (-not $NoTunerRoute) {
    $tsArgs += "--advertise-routes=$AdvertiseTuner"
    Write-Host "    advertising $AdvertiseTuner (tuner only)"
}
# Opens a browser for sign-in the first time; a no-op afterwards.
tailscale @tsArgs
Start-Sleep -Seconds 3

$myIp   = (tailscale ip -4 2>$null | Select-Object -First 1)
# NB: assigning a try/catch to a variable is PowerShell 7+ syntax; this box
# is Windows PowerShell 5.1, so do it the long way.
$myName = $null
try {
    $myName = (tailscale status --json 2>$null | ConvertFrom-Json).Self.DNSName.TrimEnd('.')
} catch {
    $myName = $null
}

if (-not $NoPowerChanges) {
    Write-Host '==> keeping the machine reachable'
    # Screen capture needs a live session, so the box must not sleep while
    # plugged in. Display may still blank; that does not stop Sunshine.
    powercfg /change standby-timeout-ac 0
    powercfg /change hibernate-timeout-ac 0
    # Lid close on AC -> do nothing (0). Laptops otherwise sleep mid-stream.
    powercfg /setacvalueindex SCHEME_CURRENT 4f971e89-eebd-4455-a8de-9e59040e7347 `
             5ca83367-6e45-459f-a27b-476b1d01c936 0
    powercfg /setactive SCHEME_CURRENT
    Write-Host '    sleep disabled on AC; lid-close set to do nothing'
}

Write-Host '==> checking the encoder'
$gpu = (Get-CimInstance Win32_VideoController | Where-Object Name -match 'NVIDIA').Name
if ($gpu) { Write-Host "    $gpu -- NVENC available" }
else { Write-Host '    no NVIDIA GPU found; Sunshine will fall back to a slower encoder' -ForegroundColor Yellow }

Write-Host ''
Write-Host '================ REMAINING STEPS (manual) ================'
Write-Host "Tailscale address : $myIp"
if ($myName) { Write-Host "MagicDNS name     : $myName" }
Write-Host ''
Write-Host '1. SUNSHINE: open https://localhost:47990 in a browser.'
Write-Host '   Accept the self-signed certificate warning (expected, it is local).'
Write-Host '   Set a STRONG username and password on first visit -- this UI is'
Write-Host '   reachable from the LAN and from every device on your tailnet.'
Write-Host '   Confirm the encoder shows NVENC, and leave the "Desktop"'
Write-Host '   application entry in place -- that is the whole-screen one.'
Write-Host ''
if (-not $NoTunerRoute) {
    Write-Host '2. ROUTE: approve the advertised route in the admin console:'
    Write-Host '      https://login.tailscale.com/admin/machines'
    Write-Host "   Find this machine, Edit route settings, approve $AdvertiseTuner."
    Write-Host '   Until approved, the route is advertised but not carried.'
    Write-Host ''
}
Write-Host '3. AUTH KEY for the remote machine (so they never see your login):'
Write-Host '      https://login.tailscale.com/admin/settings/keys'
Write-Host '   Generate an auth key: expiry short, Reusable OFF, Ephemeral OFF.'
Write-Host '   Send it with setup-remote-client.ps1 to whoever runs that side.'
Write-Host ''
Write-Host '4. PAIRING: when they open Moonlight they get a 4-digit PIN.'
Write-Host '   Enter it at https://localhost:47990 -> PIN tab.'
Write-Host ''
Write-Host '5. VERIFY FROM AWAY -- not from this house Wi-Fi. Tether to cellular'
Write-Host '   and confirm the whole path. A LAN test proves nothing here.'
Write-Host '=========================================================='
