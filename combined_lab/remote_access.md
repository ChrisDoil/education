# Remote desktop access — Victus, from outside the LAN

Implements `README.md` **Goal 1** for the Victus desktop itself. Primary
use case: watching the OTA TV feed from the HDHomeRun Flex Duo while away
from the house. Companion scripts: `setup-remote-host.ps1` (the Victus)
and `setup-remote-client.ps1` (the viewing machine).

## Status — resume here (as of 2026-09-27)

**Where it stands.** Scripts written, ASCII-clean and parse-verified
against Windows PowerShell 5.1. On the Victus, `setup-remote-host.ps1`
has run: **Tailscale 1.102.4 and Sunshine 2026.914.233613 are installed**
and the tuner route is being advertised. **Blocked on interactive
sign-in** — `tailscale status` reports `NeedsLogin`; someone has to open
the auth URL it prints and authenticate. Re-run the host script (it is
idempotent) or just `tailscale up --unattended
--advertise-routes=192.168.5.56/32` to get a fresh link. After that:
Phase B (Sunshine password + NVENC check), then Phase C.

PowerShell 7.6.6 is installed alongside 5.1, but `powershell.exe` is
still 5.1 and always will be — PS7 lives beside it as `pwsh.exe`. A
recipient running the client script will get 5.1, so the ASCII and
5.1-compatibility constraints below are not optional.

**Why not port forwarding.** Goal 1's rule is *"nothing is port-forwarded
and nothing is exposed to the public internet."* Port forwarding also
isn't needed for LAN-to-LAN at all, and an exposed RDP/VNC port is among
the most-scanned attack surfaces there is. Tailscale gives the same
result with nothing listening publicly, and keeps working behind CGNAT.

**Why not RDP.** This machine is **Windows 11 Home**, which has no RDP
*server* — Home can only be an RDP client. Pro would cost ~$99.

**Why Sunshine + Moonlight and not RustDesk/VNC/AnyDesk.** Those encode
on the CPU and target static desktops; full-motion video smears. Sunshine
uses the RTX 4070's NVENC and was built for 60 fps. It is also the
*lighter* option on the wire: HEVC at ~20 Mbps beats forwarding the
tuner's ~19 Mbps of MPEG-2, which the Flex Duo cannot transcode down.

## Measured facts this is built on (2026-09-27)

| Fact | Value | Consequence |
|---|---|---|
| Host OS | Windows 11 **Home** 26200 | No RDP server |
| Host GPU | NVIDIA **RTX 4070 Laptop** | NVENC H.264 / HEVC / AV1 |
| Host | HP Victus, `192.168.4.158`, Wi-Fi | Must stay awake and logged in — Phase D |
| Internet | **125 Mbps down / 51–78 Mbps up** | Bandwidth is not a constraint |
| Tuner | Flex Duo `HDFX-2US`, `192.168.5.56` | **No transcoding** — ~19 Mbps MPEG-2 only |
| LAN | eero, `192.168.4.0/22` | No web UI; all config in the eero app |
| PowerShell | **5.1**, not 7 | Scripts must avoid PS7-only syntax |

> **Keep the `.ps1` files pure ASCII.** PowerShell 5.1 reads a BOM-less
> file as ANSI, so a UTF-8 em-dash inside a quoted string turns into
> mangled bytes containing a stray quote and the whole file fails to
> parse. This bit `setup-sdr-windows.ps1` too (fixed 2026-09-27). Check
> with `grep -P '[^\x00-\x7F]' *.ps1` before committing.

## Phase A — Tailscale on the host

Admin PowerShell on the Victus:

```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
.\setup-remote-host.ps1
```

Installs Tailscale and Sunshine, runs `tailscale up --unattended`,
advertises a `/32` route to the tuner, disables sleep on AC, and prints
the tailnet address.

**This tailnet (2026-09-27):** the Victus is `dantes`, MagicDNS
`dantes.tailae5dfd.ts.net`, tailnet IP `100.114.25.83`. That value — not
the Windows computer name and not the LAN IP `192.168.4.158` — is what
goes in Moonlight's host field and the client script's `-HostName`.

`--unattended` is the one not to skip: without it the tunnel drops at
logout, and the host goes unreachable exactly when nobody is there to fix
it. Enable **MagicDNS** in the admin console so the host has a name.

**Pass criterion:** `tailscale status` lists this machine as online.

## Phase B — Sunshine configuration (manual)

Open `https://localhost:47990`, accept the self-signed cert, and set a
**strong** username and password on first visit — this UI is reachable
from the LAN and from every device on the tailnet. Confirm the encoder
reads NVENC. Leave the built-in **Desktop** entry alone; that is the
whole-screen one, which is what watching TV needs.

## Phase C — the viewing machine

The remote machine is run by someone else, so it must be set up **without
handing over the Tailscale login**. The mechanism is a pre-authorized
auth key:

1. Generate at `https://login.tailscale.com/admin/settings/keys` —
   **short expiry, Reusable OFF, Ephemeral OFF.** Tag it if you want ACLs
   to scope it.
2. Send `setup-remote-client.ps1` plus the key and the host's name:

   ```powershell
   Set-ExecutionPolicy -Scope Process Bypass -Force
   .\setup-remote-client.ps1 -AuthKey 'tskey-auth-...' -HostName '<magicdns-name>'
   ```

3. They report the 4-digit PIN Moonlight shows; enter it at
   `https://localhost:47990` → PIN tab.

A key is a credential — send it over something private, and revoke it in
the admin console once the machine is joined. Consider an ACL limiting
that device to the Victus rather than the whole tailnet.

**Moonlight will not find the host by itself.** Discovery is mDNS and
Tailscale carries no broadcast traffic; the host must be added manually
by name or `100.x` address. The script says so in its closing output.

## Phase D — keep the host reachable

- Sleep off on AC, lid-close set to "do nothing" — done by the script.
- Sunshine runs as a service and survives logout, but **screen capture
  needs a logged-in session**, so leave the machine logged in.
- Tailscale "Run unattended" confirmed on.

## Phase E — optional: native HDHomeRun app remotely

Better than screen sharing for *pure TV watching* — native decode, real
channel changing, and the Victus only needs to be powered on, not
displaying anything. The Flex Duo can't run Tailscale, so the Victus
routes to it (the host script advertises this already):

```powershell
tailscale up --advertise-routes=192.168.5.56/32
```

Approve the route at `https://login.tailscale.com/admin/machines`; the
client joins with `--accept-routes` (the client script does). Then add
the tuner **by IP** in the remote HDHomeRun app — its discovery is UDP
broadcast and won't cross the tunnel either.

The `/32` deliberately exposes **only the tuner**. Prefer it over
`192.168.4.0/22` unless full LAN access is actually wanted.

Bandwidth: ~19 Mbps per stream against 51+ Mbps upload, so one remote
stream is comfortable. Two tuners total, and a remote stream consumes one
exactly like a local client.

## Verification

Do these in order; 1–3 can pass while the real path is broken.

1. `tailscale status` on both — online, and the path reported **direct**,
   not via a DERP relay. Relayed works but is bandwidth-limited and will
   stutter at 1080p60. `tailscale ping -c 4 <host>` says which.
   **If it says "via DERP", check for a commercial VPN before anything
   else** — see the NordVPN note under Notes and risks. `tailscale
   netcheck` confirms it: an empty `PortMapping:` line and a *distant*
   "nearest DERP" both mean something is rewriting your egress.
2. Moonlight connects and the desktop appears.
3. **Genuinely away, not just off Wi-Fi.** Goal 1 already insists on this:
   test from the remote machine tethered to a phone on **cellular data**.
   A test from house Wi-Fi proves nothing — it can succeed over the LAN
   while the remote path is dead.
4. **The actual use case:** play a channel in the HDHomeRun app on the
   Victus and watch it remotely for several minutes. Smooth motion, audio
   in sync, no stutter. Sunshine's log reports dropped frames; if there
   are any, lower the client bitrate before changing anything else.
5. Phase E, if done: the remote HDHomeRun app tunes `192.168.5.56`
   directly and plays.
6. **Confirm nothing was exposed:** no port-forward rules added in the
   eero app, and nothing listening on the home public IP.

## Notes and risks

- **NordVPN breaks the direct path (found 2026-09-27).** The Victus runs
  NordLynx, which holds the default route (`10.5.0.2` -> `10.5.0.1`) and
  egresses at `187.14.93.59` (Datacamp, San Jose). Consequences: `tailscale
  netcheck` reports **`PortMapping:` empty** — Nord's NAT offers no
  UPnP/NAT-PMP/PCP — so hole punching fails and Tailscale falls back to a
  **DERP relay**. Measured `tailscale ping` to the Surface Book: *"via
  DERP(ord) 121-386ms, direct connection not established."* The giveaway
  in netcheck is the **Honolulu DERP at 115.7 ms** while sitting in
  Honolulu; traffic is going Hawaii -> San Jose -> back. Relayed links are
  bandwidth-limited and will stutter at 1080p60.

  Fix, in order of preference:
  1. **NordVPN split tunneling** — exclude `tailscaled.exe` and
     `sunshine.exe` so they use the real ISP path. Keeps the VPN for
     everything else.
  2. **Disconnect NordVPN** while streaming.
  3. Accept the relay for light desktop use only; do not expect smooth TV.

  LAN traffic is unaffected — the tuner at `192.168.5.56` stays reachable
  with Nord up — so this only hurts the remote path.
- **Check both ends.** If the viewing machine also runs NordVPN, it has the
  same problem independently; both ends need a clear path for a direct
  connection.
- **eero Secure filtering** already blocked a private LAN address in a
  browser once this month. If Tailscale can't reach its coordination
  server, that filter is the first suspect.
- **Sunshine's web UI (47990)** is reachable from LAN and tailnet — hence
  the strong password. It is not internet-reachable, since nothing is
  forwarded.
- **Placeshifting** your own antenna feed to yourself for personal
  viewing is the long-standing Slingbox pattern; this stays a
  single-household, single-viewer setup, not a retransmission service.
- **Alternative not chosen:** a media server (Jellyfin/Plex) on the
  always-on Hub NAS with the Flex Duo as its tuner is the better
  architecture if remote TV becomes routine — it transcodes per client
  and needs no laptop awake. Larger build, and the Hub isn't serving yet
  (nothing answered SSH or 443 in the 2026-09-27 LAN scan). Revisit as a
  Goal 1 follow-up.

## Results log

- [x] Phase A — 2026-09-27: Tailscale + Sunshine installed, signed in.
      Victus is **`dantes` / `dantes.tailae5dfd.ts.net` / `100.114.25.83`**.
      Tuner route `192.168.5.56/32` advertised **and approved** (it appears
      under `PrimaryRoutes`). Peer already present: `Doil-SurfaceBook3` /
      `100.101.111.16`. SunshineService Running, listening on 47984 /
      47989 / 47990.
- [ ] **BLOCKER** — path to the peer is **relayed via DERP**, not direct,
      because NordVPN holds the default route. Fix split tunneling or
      disconnect it, then re-check with `tailscale ping -c 4 <peer>`.
- [ ] Phase B — Sunshine configured, NVENC confirmed, password set
- [ ] Phase C — remote machine joined, paired
- [ ] Phase D — sleep/power confirmed, unattended confirmed
- [ ] Phase E — tuner route approved, remote HDHomeRun app tunes
- [ ] Verification — **confirmed from cellular**, TV watched end to end
