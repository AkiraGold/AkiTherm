# AkiMacCheck

Native macOS menu-bar app for remote fan health over SSH. Lives next to Now Playing: fan icon + package temperature — orange when something needs attention, grey when the host is unreachable.

Click for a popover with the remote hostname, actual/commanded RPM, package temp, controller mode, `fanctl` service state, and recent journal warnings. **Clear warnings** only updates an ack timestamp on the host so older lines stop showing; the journal itself is kept. The app is an SSH client only — nothing is installed on the remote side.

![Menu bar](docs/screenshots/menubar.png)

![Popover](docs/screenshots/popover.png)

## What it does

- Menu-bar fan icon + package temperature (tints on warn / offline)
- Popover: remote hostname, RPM in/out, mode (SMC automatic vs fanctl manual), service state, warnings
- **SSH** opens Terminal to the configured host (Host Settings for the alias)
- Clear warnings → writes `/var/lib/fanhealth/acked-at` on the host
- Optional remote shutdown from the popover
- Polls over SSH every 15s idle, faster while the popover is open
- Login item on first launch; no Dock icon (`LSUIElement`)

## Stack

- **Client:** Swift 5.9+ / AppKit + SwiftUI menu-bar agent
- **Transport:** `/usr/bin/ssh` (`BatchMode`, your `~/.ssh/config` + key)
- **Remote:** Linux with applesmc sysfs, systemd `fanctl`, and `fanhealth` journal tags

## Setup

### Client (where AkiMacCheck runs)

Needs Swift 5.9+ (Command Line Tools are enough; Xcode optional) and SSH key auth to the host.

```bash
# ~/.ssh/config — default alias is "macmini" (editable in Host Settings)
Host macmini
  HostName <ip-or-dns>
  User <you>
  IdentityFile ~/.ssh/id_ed25519
```

```bash
Scripts/build-app.sh
open ~/Applications/AkiMacCheck.app
```

### Remote (what must already be there)

Nothing from this repo is installed on the host. It expects:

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
- **Remote:** `Macmini6,2`, Debian 13.8 (trixie), Linux `6.12.121+deb13-amd64`, applesmc + `fanctl.service` (`/usr/local/bin/fanctl-pkg.sh`)

## License

All rights reserved.
