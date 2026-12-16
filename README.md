# AkiMacCheck

Native macOS menu-bar app for the Mac Mini’s fan health. Lives next to Now Playing: fan icon + package temperature — orange when something needs attention, grey when the Mini is unreachable.

Click for a popover with actual/commanded RPM, package temp, controller mode, `fanctl` service state, and recent journal warnings. **Clear warnings** only updates an ack timestamp on the Mini so older lines stop showing; the journal itself is kept. The app is an SSH client only — no agent is installed on the Mini.

![Menu bar](docs/screenshots/menubar.png)

![Popover](docs/screenshots/popover.png)

## What it does

- Menu-bar fan icon + package temperature (tints on warn / offline)
- Popover: RPM in/out, mode (SMC automatic vs fanctl manual), service state, warnings
- Clear warnings → writes `/var/lib/fanhealth/acked-at` on the Mini
- Optional remote shutdown from the popover
- Polls over SSH every 15s idle, faster while the popover is open
- Login item on first launch; no Dock icon (`LSUIElement`)

## Stack

- **Client:** Swift 5.9+ / AppKit + SwiftUI menu-bar agent
- **Transport:** `/usr/bin/ssh` (`BatchMode`, your `~/.ssh/config` + key)
- **Mini:** Linux with applesmc sysfs, systemd `fanctl`, and `fanhealth` journal tags

## Setup

### Client Mac (where AkiMacCheck runs)

Needs Swift 5.9+ (Command Line Tools are enough; Xcode optional) and SSH key auth to the Mini.

```bash
# ~/.ssh/config — default host name is "macmini" (editable in the popover settings)
Host macmini
  HostName <mini-ip-or-dns>
  User <you>
  IdentityFile ~/.ssh/id_ed25519
```

```bash
Scripts/build-app.sh
open ~/Applications/AkiMacCheck.app
```

### Mini (what must already be there)

Nothing from this repo is installed on the Mini. It expects:

- **SSH** reachable with key auth (no password prompt — `BatchMode=yes`)
- **applesmc** sysfs: `/sys/devices/platform/applesmc.768/fan1_{input,output,manual}` and package temp via `/sys/class/hwmon/hwmon1/temp1_input`
- **`fanctl`** systemd unit (`systemctl is-active fanctl`)
- **`fanhealth` / `fanctl-pkg.sh`** journal tags for MISMATCH / HOT / not-active / STALL warnings
- **passwordless sudo** (`sudo -n`) for:
  - `journalctl -t fanhealth -t fanctl-pkg.sh …`
  - creating `/var/lib/fanhealth` and writing `acked-at` (Clear warnings)
  - `shutdown -h now` if you use remote shut down

## Scripts

```bash
Scripts/build-app.sh
open ~/Applications/AkiMacCheck.app
```

## Layout

```text
docs/screenshots/               README images
Sources/AkiMacCheck/main.swift  status item, SSH poller, SwiftUI popover
Info.plist                      agent app bundle metadata (LSUIElement)
Scripts/build-app.sh            release build, bundle, ad-hoc sign → ~/Applications
```

## Tested on

- **Client:** MacBook Air (M3) — `Mac15,12`, macOS 27.2.1 (`26B131`)
- **Mini:** Mac mini (Late 2012) — `Macmini6,2`, Debian 13.8 (trixie), Linux `6.12.121+deb13-amd64`, applesmc + `fanctl.service` (`/usr/local/bin/fanctl-pkg.sh`)

## License

All rights reserved.
