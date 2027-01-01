---
title: "gliff on Debian 13 / ParrotOS 7 without risking the desktop"
description: "Read-only preflight, a container stage, then the real install with a rollback, for a Debian 13 machine you use every day"
slug: gliff-debian
author: "El (LaurentFough) with Claude"
type: guide
date-created: 2027-01-01
date-modified: 2027-01-01
date-published:
source: "https://github.com/LaurentFough/gliff"
domain: gliff
url: "https://github.com/LaurentFough/gliff/blob/feature/debian-preflight/docs/debian.md"
draft: true
tags: [gliff, debian, parrotos, hyprland, preflight]
keywords: [trixie-backports, apt pinning, apt-get -s, distrobox, rollback]
---

# gliff on Debian 13 / ParrotOS 7

gliff-server needs Hyprland **0.54 or newer** (the `ext-image-copy-capture-v1`
protocol it captures with). Debian 13 ships 0.41.2, and trixie-backports has
0.55.2. gliff is tested on 0.56.2, so 0.55 should work but hasn't been tested.
**ParrotOS 7.5 has its own Hyprland, 0.57.2** (`0.57.2+ds-1parrot11`, found by
the first preflight run, 2026-12-31). So on Parrot you don't need backports,
and the preflight's install.sh then adds no source and no pin.

There are three stages, and each one only goes ahead if the one before passed.

## Stage 1: the preflight (changes nothing)

```sh
scripts/debian-preflight.sh --self-test   # the parser, on built-in samples
scripts/debian-preflight.sh               # as your user, not root
```

What it does:

* Runs apt against a **copy** of your sources, plus trixie-backports, with its
  own lists and cache in a temporary folder. It reads your real dpkg status, so
  its simulation (`apt-get -s`) shows exactly what `sudo apt install` would do.
* Uses a **pin** that refuses everything from backports except the Hyprland
  family (`hypr*`, `aquamarine*`, the Hyprland portal). Without the pin, apt
  could pull in a newer mesa, libinput or wayland, and Plasma uses those.
* Reports FAIL for any removal, and for any upgrade from backports outside that
  family. An upgrade from Debian's own updates is a WARN: update the system
  first, then run the preflight again, so the only change left is the new
  packages.
* Installs **without Recommends** by default. On Parrot, `hyprland` recommends
  `parrot-desktop-hyprland`, which brings a whole second desktop: waybar,
  Thunar, blueman, nm-applet, mako, gtklock, wsdd, pipewire-audio… (96
  packages instead of about 15). gliff-server needs only Hyprland and its
  portal. `--with-recommends` keeps them.
* Downloads the planned packages (as you, into a temporary folder) and looks
  inside them: desktop autostart entries that would also start in Plasma,
  system services enabled at install, alternatives such as
  `x-session-manager` or `x-terminal-emulator`, setcap, and polkit and udev
  rules (`--no-scan` skips this).
* Also checks the display manager and sessions, the KDE portal, the GPU
  (VA-API H.264, Vulkan), disk space and snapshot tools.
* Saves `dpkg --get-selections` and writes `install.sh` and `rollback.sh` to
  `~/gliff-preflight`.

Exit code 0 means PASS, 2 means warnings only, 1 means do not install.

## Stage 2: try it in a container (optional; the host is not changed)

```sh
sudo apt install distrobox podman         # check it first: scripts/debian-preflight.sh -x "distrobox podman"
distrobox create -n hypr -i debian:trixie
distrobox enter hypr -- sh -c 'echo "deb http://deb.debian.org/debian trixie-backports main" | sudo tee /etc/apt/sources.list.d/bp.list &&
  sudo apt update && sudo apt install -y -t trixie-backports hyprland'
distrobox enter hypr -- Hyprland          # opens as a window inside Plasma
```

Then build gliff-server in the container and connect from the Mac. This tests
Hyprland 0.55 with gliff without touching the host's packages.

## Stage 3: install

1. Take a snapshot if you have Timeshift or Snapper.
2. Run `~/gliff-preflight/install.sh`. It adds the source and the pin, and runs
   the simulation again. If apt's plan differs from what the preflight saw, it
   stops before installing anything.
3. Log in to Plasma as usual. Hyprland is a separate entry at the login screen,
   and its portal is only used in Hyprland sessions.

To undo, run `~/gliff-preflight/rollback.sh`, then compare with the saved
selections.

## A desktop in Hyprland: ParrotOS's own (parrot-desktop-hyprland)

```sh
scripts/debian-preflight.sh -x "parrot-desktop-hyprland" --with-recommends
sudo timeshift --create --comments "before parrot-desktop-hyprland"
~/gliff-preflight/install.sh
~/gliff-preflight/plasma-guard.sh     # --undo removes what it added
```

The first Parrot run (2026-12-31) showed what reaches Plasma:

* **blueman's tray applet**, an autostart entry with no `NotShowIn=KDE`.
  plasma-guard.sh puts a copy in `~/.config/autostart` with `NotShowIn=KDE;`.
* **waybar, mako, hyprpaper and hypridle**, user services Debian enables for
  every graphical session, and Plasma starts one too. plasma-guard.sh adds a
  drop-in to each one, `/etc/systemd/user/<unit>.d/gliff-only-hyprland.conf`
  with `ConditionEnvironment=XDG_CURRENT_DESKTOP=Hyprland`. Plasma sets
  `XDG_CURRENT_DESKTOP=KDE`, so they're skipped there.
* **blueman-mechanism**, a system helper started over D-Bus on request. It's
  listed, not changed.
* **XFCE/Thunar settings** under `/etc/xdg/xfce4`, `/etc/xdg/Thunar` and
  `/etc/xdg/tumbler`. Only those programs read them (a note, not a warning).

Hyprland doesn't read autostart entries, so the copies change nothing there.

## What this does and doesn't cover

* **Covered, almost for certain:** what changes at the package level. A PASS
  means the install only adds packages, with no upgrades or removals, so
  nothing Plasma runs on is replaced.
* **Not covered by apt:** the maintainer scripts of the new packages (polkit
  rules, setcap, udev rules), and what happens at run time in Hyprland 0.55.
  The Hyprland packages don't touch Plasma's session. Stage 2 covers the run
  time.

## References

```bibtex
@manual{apt-get,  title={apt-get(8)}, organization={Debian}, url={https://manpages.debian.org/trixie/apt/apt-get.8.en.html}}
@manual{apt-prefs,title={apt\_preferences(5)}, organization={Debian}, url={https://manpages.debian.org/trixie/apt/apt_preferences.5.en.html}}
@misc{backports,  title={Debian Backports: Instructions}, url={https://backports.debian.org/Instructions/}}
@misc{hyprland-bpo,title={hyprland package tracker}, url={https://tracker.debian.org/pkg/hyprland}}
@misc{distrobox,  title={Distrobox documentation}, url={https://distrobox.it/}}
```
