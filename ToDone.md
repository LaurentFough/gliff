---
title: "gliff for macOS: ToDone (running report)"
description: "Running state of LaurentFough's gliff fork: upstream PRs, features added, pending work, and a log entry for every commit or merge."
slug: gliff-macos-todone
author: LaurentFough
type: report
date-created: 2026-10-29
date-modified: 2026-11-04
date-published:
source: https://github.com/LaurentFough/gliff
domain: remote-desktop
url: https://github.com/LaurentFough/gliff/blob/acrogenesis/macos-client-host/ToDone.md
draft: true
tags: [gliff, macgliff, macos, report, changelog]
keywords: [upstream PRs, VideoToolbox, Metal, settings, signing, Makefile, PR 80 sound, CoreAudio, wpctl]
---

# gliff for macOS: ToDone

A running report for the fork `LaurentFough/gliff`.

**Updating it:** with every commit or merge to the fork:

- add a dated entry at the top of the [Log](#log);
- bump `date-modified` in the frontmatter;
- update whichever sections (state, PRs, features, pending) the change affects.
- when a feature lands or its status changes, update [ForkNews.md](ForkNews.md) and the same list under "New in this fork" in the README.

The log is newest first, and each entry names the commit.

## State

| | |
|---|---|
| Working branch | `acrogenesis/macos-client-host` (see Log for the latest commit) |
| Pushed to | `LaurentFough/gliff` only (never acrogenesis or omacom) |
| Ahead of acrogenesis' branch | see `git rev-list --count origin/acrogenesis/macos-client-host..HEAD` |
| Last updated | 2026-10-31 |

### Branches on the fork

| Branch | Contents | Status |
|---|---|---|
| `acrogenesis/macos-client-host` | #47 base, signing and install fixes, Makefile, #98, Mac settings, GPU video, #80 sound, Mac sound, host mute, Mac reconnect, Mac tabs, known machines, auto-reconnect, one app (panels), quit on last window, About, screenshots, plan docs, ToDone.md, build-once installs, Linux packages, CI releases, Command line, mesh machines, Mac host sound, Decode, Connection Info, SSH user, Settings + / − | working branch |
| `main` | upstream, untouched | — |

The working branch is the fork's default branch (2026-10-31). The ten feature branches merged into it were deleted from the fork on 2026-10-31. Also kept: `archive/gliff-mac-objc2` (the old objc2 prototype).

## Upstream PRs

| PR | What it is | Status |
|---|---|---|
| #47 | acrogenesis' macOS client and host | **Base** of the fork, not merged in |
| #98 | Settings window, per-machine tab menu | **Merged** (`9bd7870`), then brought to the Mac client |
| #5 | dhh's native macOS client (VideoToolbox + Metal) | **Ported, not merged**: only its GPU video path. **Merged** (`354e80d`) |
| #80 | Sound from Linux hosts | **Merged** (with the Mac sound work), tested Linux host → Mac |
| #26 | — | **Deferred**; not looked at yet |

## Features added

### Building, signing and installing on a Mac

- Signing without a paid Apple Developer account, using a self-signed `gliff-local` identity created by `bin/setup-macos-signing`.
- Install fixes:
  - the saved signing identity is read with `plutil`;
  - binary paths come from cargo, so a custom `target-dir` works.
- A `Makefile` over the `bin/` and `scripts/` tools:
  - `help`, `doctor`, `build`, `check`, `fix`, `test`, `e2e`, `clean`, `distclean`;
  - `macos`, the full pipeline (sign, build, install, verify), plus `verify`, `signing`, `app`, `install`, `package`, `package-release`;
  - `video-check`, and the `dev` and `discovery` targets.
- Every make step is logged to `target/logs/`.
- Test fix: the ssh login-shell test no longer depends on the developer's shell setup.

### Settings (#98 on both clients)

- A new `gliff-settings` crate shared by the Linux and Mac clients. It saves to `~/.config/gliff/config.toml` and keeps keys it doesn't own.
- Layering: built-in defaults < `[defaults]` < command-line options < `[overrides."user@host"]`. Old `recent_machines` entries are migrated.
- Mac picker: a Settings button, per-machine screen choice, and in-window choices remembered per host and port.
- Mac viewer: a Machine menu with mirror, private screen, clipboard and Reconnect. Changes apply live, or reconnect when they have to.
- A Mac settings window. The picker check also covers settings and migration.

### GPU video (#5 port)

- VideoToolbox hardware H.264 decode of both streams, a Metal 4:4:4 (AVC444) recombine, and presentation through a `CAMetalLayer` with no frame copies.
- The client asks hosts for 4:4:4 first when the Mac has hardware decode.
- Automatic CPU (OpenH264) fallback when there is no hardware decoder or after repeated decode errors. To force it: `--video cpu`, or `decode = "cpu"` in the config.
- The pipe carries coded bytes (kilobytes per frame) instead of decoded pixels (megabytes).
- `make video-check` passes on all four cases:

  | Case | GPU avg (ms) | CPU avg (ms) | Speed-up |
  |---|---:|---:|---:|
  | 1080p 4:2:0 | 3.73 | 5.92 | 1.6× |
  | 1080p 4:4:4 | 4.44 | 5.62 | 1.3× |
  | 4K 4:2:0 | 6.68 | 12.08 | 1.8× |
  | 4K 4:4:4 | 6.90 | 18.81 | 2.7× |

### Sound (#80, plus the Mac and the host mute)

- #80: Linux hosts send what applications play as Opus (PipeWire `pw-record` + graph linker, or `parec`); Linux viewers play it through ALSA. Echo-free when two machines show each other.
- The Mac viewer plays it through #80's `gliff-audio` (Opus, jitter buffer, cpal on CoreAudio). **Machine ▸ Play Sound** is the same top-level `muted` key as the Linux speaker button; `--no-audio` starts muted. Oversized packets are refused.
- `gliff-server --mute-local-audio`: the host's speakers are muted while the client plays its sound, following a new default output, and restored on sound off, session end, or a crash (watchdog). PipeWire path only. Set it as the machine's server command.

### Mac tabs and reconnect (merged 2026-10-29; tested 2026-10-30)

- **Tabs:** one viewer process hosts every connection as a native macOS tab. The tab bar's + or File ▸ New Tab opens the connection window; Window menu tab commands; every tab stays connected; only visible tabs play sound; the clipboard and Machine menu follow the active tab; open tabs reopen at launch (`[[open_tabs]]`), closing a tab forgets it.
- **Reconnect:** a failed or dropped session shows its error with a Reconnect button (and Machine ▸ Reconnect). Sessions that had connected retry automatically, 5 × 1.5 s as on Linux; a failed first connect waits, so SSH prompts do not repeat; incompatible servers are never retried.
- Bridge: packet kind 6 (TARGET window), events carry `"window"`; the Rust `Hub` routes them.

### Known machines in the connection window (merged 2026-10-30; tested)

- A sidebar in the connection window (at launch and for File ▸ New Tab) lists the config's `machines`, newest first, with a search field; choosing one fills the address and its screen; double-click connects.
- The SSH Address field completes inline from the same list while typing forward; deleting keeps the typed part.
- The client sends `machines` with `machine_settings` (test extended); the picker check covers the list, search, choosing and completion.
- **+** opens an Add a Machine sheet (as Settings' +, filled in from the SSH Address field since 2026-11-04) and adds it to `machines`; **−** forgets the selected machine (asks first): `Store::forget` removes it from `machines`, `[overrides]` and `[[open_tabs]]`, as the Linux client's Forget.

### Per-machine auto-reconnect (merged 2026-10-30; tested on the Mac)

- New shared setting `auto_reconnect` (default on) in `gliff-settings`, per machine or in `[defaults]`.
- Off: not reopened at launch, and a dropped session waits for Reconnect (Mac: the error says so; Linux: "click the tab to reconnect"). Changing it never reconnects a session, on either client.
- Mac: Machine ▸ Reconnect Automatically (checkbox) and a Reconnect row in Settings. Linux honours it; its settings window does not show it yet.

### One app on the Mac (merged 2026-10-31; tested)

- Settings and File ▸ New Tab open inside the viewer (`crate::panel`, `open_panel` / `close_panel`, routed by window id like tabs): one Dock icon, ⌘-Tab entry and menu bar. The connection window at launch opens in the viewer too since 2026-11-03 (the viewer starts `idle`, without a tab).
- New Tab: a sheet over a tab without a live session; its own window over a connected tab or with no tab. ⌘, brings an open Settings forward; the viewer has an Edit menu.
- Settings ▸ **Connect** (or double-click a machine) opens it in a new tab (`connect_machine`).
- The connection window's nearby list takes a taller window's height.
- Settings ▸ General ▸ **Quit Gliff when its last window closes** (`quit_on_last_window`, default off); off, Gliff stays open and ⌘T or the Dock icon opens the connection window.
- Gliff ▸ **About Gliff**: version and build ID (commit, `-dirty`, arch; `GLIFF_BUILD_ID` overrides).

### Discovery, checks and screenshots

- Discovery needs `gliff-discovery` on each host: the Arch package says so after install; `docs/macos.md` leads with it.
- `scripts/check.sh` stops early when Rust is older than `rust-version` (1.87), with how to update.
- README / ForkNews screenshots (`docs/images/`): connection window, tabs, Settings ▸ Reconnect, Machine menu mockup (`docs/images/src/`), features outlined in red.

### Build once, install on other Macs (merged 2026-10-31; tested)

- `GliffBuildID` in the app's `Info.plist` (commit, `-dirty`, architecture). `make install` skips the build when the installed app is the same clean build with the same signing identity and a valid signature; `FORCE=1` rebuilds.
- `make install-package ZIP=…`: checksum, architecture and macOS checks, quarantine removed, re-signed with the receiving Mac's identity, installed, verified.
- `make release-upload` / `make install-release`: the ZIP as a pre-release `macos-COMMIT` on GitHub (gh), installed through `install-package`.
- Shared `bin/lib/macos-install.sh` (identity choice, signing, safe swap) used by all three installers. Makefile 0.4.0. Apple Silicon only for now.

### Docs

- `ForkNews.md` (the short list of what the fork adds, also near the top of the README), README fork notes, `docs/macos.md`, `docs/settings.md`, and the crate list in `docs/architecture.md`.
- Future-feature plans in `docs/feature-future/`: the iOS/iPadOS client and several clients on one desktop.
- In the macGliff project: ADR 0001, the GPU video decision with its results.

## Pending

### Sound

Support today:

| Host → client | Sound |
|---|---|
| Linux → Linux | Yes (#80; tested on the working branch 2026-10-31) |
| Linux → Mac | Yes (tested 2026-10-29), including `--mute-local-audio` |
| Mac → any | Yes: Mac → Mac and Mac → Linux tested 2026-11-04 (ScreenCaptureKit audio → Opus). Host speakers on a Mac host: built on `feature/mac-host-speakers`, testing pending |

- [x] Linux host → Linux client with sound, on the merged working branch (tested 2026-10-31).

### Deferred testing

- [x] #98's settings on the Linux client (tested 2026-10-31).
- [x] Mac tabs: several machines connected at once, each in its own tab (tested 2026-10-30).
- [x] Mac tabs (tested 2026-10-30): sound follows the visible tab, and stays off for a hidden tab across a reconnect and while minimised; drag a tab out; the Machine menu follows the active tab; clipboard to the active tab's machine; quit with two tabs and relaunch (both reopen); close one, quit, relaunch (only the other).
- [x] Mac tabs: Window ▸ Merge All Windows (T5) works since the Window menu lists the tab commands (retested 2026-10-30).
- [x] Mac reconnect (tested 2026-10-30): a dropped session retries and recovers; after 5 attempts the error and Reconnect button, then Reconnect works; a failed first connect waits with no retries or repeated prompts; fixing the server command in Settings then Reconnect connects; other tabs keep streaming meanwhile.

### Follow-ups

- [x] A decode (GPU/CPU) option in the Mac settings window (tested 2026-11-03; better performance on a MacBook Air 15" M3).
- [x] Host speakers setting (tested and merged 2026-11-01): shared `mute_host_speakers` (default off) adds `--mute-local-audio`; Linux Settings ▸ Sound, Mac Settings ▸ Host speakers; a change reconnects.
- [x] Sound from a Mac host (tested 2026-11-03, Mac → Mac; Mac → Linux to confirm): built on `feature/mac-host-sound-info` (ScreenCaptureKit `capturesAudio` while a client plays sound, kind 7 PCM packets, `host_audio.rs` Opus); switching and remote play work; more testing: Mac → Linux, a long session.
- [x] SSH user setting, Settings + / −, mesh rows with a known user, the connection window's + sheet (tested 2026-11-04).
- [ ] Host speakers on a Mac host: built 2026-11-04 on `feature/mac-host-speakers` (Swift `HostSpeakers`: mutes the default output device while a client listens with `mute_local`, restores on sound off, session end or the next session after a kill via `~/Library/Caches/Gliff/host-speakers-muted`; leaves an already-muted Mac alone). Testing pending: does ScreenCaptureKit still record with the output muted (the client must keep hearing it)?
- [x] A warning when "Private screen" is chosen with a Mac host (tested 2026-11-03): the Mac server refuses `--headless` ("macOS supports mirroring physical displays; --headless requires a Hyprland host") and the client shows it.
- [x] Tabs on the Mac: merged 2026-10-29 (one viewer process for every connection); several connections in tabs tested 2026-10-30; the rest under Deferred testing.
- [x] Reconnect for dead sessions on the Mac: merged 2026-10-29; testing tabled, see Deferred testing.
- [x] Viewer and client CPU use and frame rate in a live GPU session (overlay tested 2026-11-03): Connection Info overlay built on `feature/mac-host-sound-info` (ⓘ title-bar button, Machine ▸ Show Connection Info ⌥⌘I: size, colour, tiers, fps, Mbit/s, decode ms, round trip, sound buffer, client and viewer CPU).
- [x] Connection window's known machines: list, search, choosing, double-click, autocomplete, File ▸ New Tab (tested 2026-10-30).
- [x] + (adds the typed address) and − (asks, then forgets the machine and its settings) (tested 2026-10-30).
- [x] Auto-reconnect on the Mac (tested 2026-10-30): Machine ▸ Reconnect Automatically off skips the launch reopen and drop retries; Settings ▸ Reconnect matches.
- [x] Auto-reconnect on Linux (tested 2026-10-31): a machine with `auto_reconnect = false` is not reopened and not retried.
- [x] `feature/macos-panels-in-viewer`: the connection window's nearby list takes the extra height when the window is made taller (reported and tested 2026-10-30).
- [x] `feature/macos-panels-in-viewer`: Settings and File ▸ New Tab open inside the viewer, not as separate apps (reported 2026-10-30; tested 2026-10-30): one Dock icon and ⌘-Tab entry; New Tab's connection window is a sheet on the front tab; Settings is a window of the viewer and ⌘, brings an open one forward; Edit ▸ Paste works in both. The connection window at launch opens in the viewer too since 2026-11-03 (the viewer starts `idle`, without a tab).
- [x] `feature/macos-panels-in-viewer`: File ▸ New Tab is a sheet over a tab with no live session (connecting, failed or dropped), else its own window (connected tab, or no tab) — corrected 2026-10-31.
- [x] `feature/macos-panels-in-viewer`: Settings ▸ Connect, or double-clicking a machine, opens it in a new tab (viewer only).
- [x] `feature/macos-panels-in-viewer`: Gliff ▸ About Gliff shows the version and build (commit, `-dirty`, arch).
- [x] `feature/macos-panels-in-viewer`: Settings ▸ General ▸ Quit Gliff when its last window closes (`quit_on_last_window`, default off). Off: last tab closed, Gliff stays open; ⌘T or the Dock icon opens the connection window; the Machine menu is greyed out. On: closing the last tab quits and the machine reopens at the next launch.
- [x] Linux settings window shows `auto_reconnect` (Settings ▸ Reconnect) (tested and merged 2026-11-01).
- [x] Discovery on the Mac (resolved 2026-10-30): the hosts were not running the `gliff-discovery` user service. `gliff-enable-discovery` on each host fixes it; the package now says so after install, and docs/macos.md leads with it.
- [ ] An iOS/iPadOS client: plan, effort and open decisions in [docs/feature-future/ios-ipados-plan.md](docs/feature-future/ios-ipados-plan.md) (Phase 0 spike first).
- [ ] Several clients on one desktop: plan, levels and open decisions in [docs/feature-future/multi-client-plan.md](docs/feature-future/multi-client-plan.md) (Level 0 test first; for later).

- [x] Command line in Settings (tested and merged 2026-11-02): Linux Settings ▸ Command line and Mac Settings ▸ Command line show the client and ssh server lines for the selected machine (and `user@host` for the defaults), follow setting changes, and Copy works; the copied client line opens the machine; the copied server line starts `gliff-server` (protocol on stdout, errors on stderr).

### Build and release

- [x] #3 (tested and merged 2026-10-31): build-once installs on `feature/macos-install-reuse` (`make install` twice, the second skips; a change then `make install` rebuilds; About Gliff shows the same build ID as `GliffBuildID`; `make package` → `make install-package` on a second Mac; `make release-upload` → `make install-release`), then merge.
- [ ] Intel Macs: a universal (arm64 + x86_64) package, or per-architecture releases. Deferred (2026-10-31): no Intel Mac on macOS to test with (the Intel Mac runs Omarchy, so it is covered by the Linux packages).
- [x] Linux prebuilt packages (tested and merged 2026-10-31): `make package` on an Arch/Omarchy machine; `make install` twice (the second skips); `make install-package PKG=…` on a second machine; `make release-upload` → `make install-release`.
- [ ] Releases built by CI (runs passed 2026-11-03 and 2026-11-04; latest `build-3c21faa38975`; `make install-release` from it still to test): `make release-ci` → the "Fork builds" run passes (macOS arm64 + Intel, Arch) → release `build-COMMIT` with all packages and checksums → `make install-release` on a Mac and on Arch/Omarchy.

### Ideas (not decided)

- [x] Mesh VPN machines (tested and merged 2026-11-03): Tailscale/Headscale and Rayfish peers in the Mac connection window (after the Bonjour computers; Refresh asks again) and in a menu by the Linux address bar. Later: NetBird (`netbird status --json`, ½ day), ZeroTier (Central API token or ZeroNSD, 1–1½ days).
- [x] Settings ▸ Connect: switch to the machine's open tab (tested 2026-11-04) instead of opening a second one: built 2026-11-04 on `feature/ssh-user-settings-tabs` (`OpenTab` list, `Hub::focus`, Swift `focus` selects the tab).
- [x] Connect in Settings at launch (tested 2026-11-04): built 2026-11-03 on `feature/mac-host-sound-info` (the launch connection window and its Settings now run in the viewer; Connect answers an open connection window: it closes and the machine opens).
- [x] Open the launch connection window inside the viewer too (tested 2026-11-04): built 2026-11-03 on `feature/mac-host-sound-info` (`Hub::open(…, idle)`, Swift `app … idle` starts with no tab and the Machine menu off); fixes the two menu bars at launch ("Gliff Edit" from the stand-alone helper when no tabs were reopened, the full one when tabs were).
- [x] Screenshots still missing: the address autocomplete, the Reconnect button on a dropped session, the File and Window menus' tab commands (mockups 2026-11-04; Machine menu and Settings images updated too).
- [ ] Screenshots: a second (lighter or dashed) outline for older fork features (the Settings window itself, Mirror/Private Screen, Share Clipboard).
- [x] Build ID: `-dirty` can lag until the next commit or Swift change: build.rs 1.3.0 re-runs on code changes (crates, Cargo.toml/lock, bin, pkgbuild) and skips swiftc when Gliff.swift is unchanged (fingerprint); "-dirty" counts those paths only, as `bin/lib/build-id.sh` 1.1.0 (2026-11-04).
- [ ] Several clients on one desktop, Level 0 test and then Levels 1–2 (see the plan above).

### Repo housekeeping

- [x] `acrogenesis/macos-client-host` is the fork's default branch (2026-10-31).
- [x] The ten merged branches are deleted from the fork (2026-10-31).
- [x] `rust-toolchain.toml` pins Rust 1.99.0 with rustfmt, clippy, rust-src and rust-analyzer (`adf8813`, 2026-10-31); `rust-version` (1.87) stays the minimum.
- [x] Rename remotes in Claude's clone (`origin` = the fork, `acrogenesis` = acrogenesis); do the same in your clones if you like.

### PR #26

- [ ] Look at it (deferred).

## Log

Newest first. Format: `### YYYY-MM-DD — summary (commit)`, then a line or two.

### 2027-01-01 — Debian preflight 1.4.0: plasma-guard.sh; merged into the working branch
Parrot run with parrot-desktop-hyprland (78 packages, no upgrades or removals) showed wrong results after the Hyprland install (FAIL: hyprland found as "none" because installed; the session entry as a WARN; VA-API read from the current display) and an understated scan (waybar, mako, hyprpaper, hypridle user services enabled for every graphical session, Plasma's too). 1.4.0: reads the installed Hyprland, vainfo on the render node (`--display drm`), user services are a WARN, /etc/xdg files only flagged where Plasma or GTK/Qt apps read them, and a generated `plasma-guard.sh` (autostart copies with NotShowIn=KDE in ~/.config/autostart; `ConditionEnvironment=XDG_CURRENT_DESKTOP=Hyprland` drop-ins; `--undo`). Tested here on blueman + waybar + mako: guard, re-run, undo. `feature/debian-preflight` merged into `acrogenesis/macos-client-host`.

### 2027-01-01 — Debian preflight 1.3.0; Hyprland installed on Parrot (feature/debian-preflight)
The user ran install.sh (Hyprland 0.57.2 + build deps), built with rustup's 1.99 (Debian's /usr/bin/cargo 1.85 came first in PATH; fixed by putting ~/.cargo/bin first), installed to /usr/local, and logs in to Hyprland; `hyprland-guiutils` was needed at first login. 1.3.0: hyprland-guiutils joins the Hyprland packages; the look inside also flags session-wide files (/etc/profile.d, environment.d, Xsession.d, /etc/xdg outside autostart, display manager config) and dpkg diversions. Tried here on im-config and xdg-user-dirs.

### 2027-01-01 — Debian preflight 1.2.0: broken third-party sources are a WARN (feature/debian-preflight)
Second Parrot run: 16 PASS, 0 WARN; Hyprland 0.57.2 from Parrot (16 packages without Recommends; 99 with the build deps), nothing from backports, nothing that starts in Plasma (hyprland's postinst sets a file capability), VA-API H.264 decode and encode and Vulkan pass, Timeshift present. The only FAIL: three third-party sources (CrossPaste, griffo.io, nushell on fury.io) failing `apt update`. 1.2.0 reports those as a WARN (they give apt no packages), and install.sh carries on past them while keeping the plan check.

### 2027-01-01 — Debian preflight 1.1.0 after the first Parrot 7.5 run (feature/debian-preflight)
First run (Parrot 7.5, lightdm, Intel Iris Xe, btrfs): no upgrades or removals, but Hyprland came from Parrot's own repo (0.57.2+ds-1parrot11), and with Recommends it pulls in `parrot-desktop-hyprland` (96 packages); the isolated `apt update` also failed. 1.1.0: `--no-install-recommends` by default (`--with-recommends`), backports source and pin only when the plan uses them, apt update errors shown in the log, and a look inside the planned .debs (autostart entries without NotShowIn=KDE, services enabled in postinst, alternatives, setcap, polkit, udev; `--no-scan`). Self-test adds 5 autostart cases; the scan was tried on blueman + avahi here.

### 2027-01-01 — Debian 13 / ParrotOS 7 read-only preflight for Hyprland + build deps (feature/debian-preflight)
`scripts/debian-preflight.sh` 1.0.0: isolated apt simulation with trixie-backports pinned to the Hyprland family; FAIL on any removal or non-Hyprland backport upgrade; GPU/desktop/disk/snapshot checks; writes guarded install.sh and rollback.sh. Self-test passes (mawk-safe); smoke-run end-to-end on Ubuntu. `docs/debian.md` adds the 3-stage plan (preflight → distrobox → install).

### 2026-11-12 — Upstream PR branches (from omacom/main 0.4.3)
`pr/linux-install-root` (2c3b6c5): upstream's `bin/install` does its root steps through GLIFF_AUTH / PACMAN_AUTH / sudo / doas / su instead of `makepkg -fsi`; `scripts/install-root-check.sh` in check.sh (fails on the old script). `pr/linux-mesh-machines` (374c062): `gliff_transport::mesh` + the address-bar mesh menu and `gliff --mesh [--offline] [--json]`, ported to upstream's `main.rs`/`recent.rs`. fmt and workspace clippy pass here; both need testing on Omarchy before the PRs are opened. Not sent to acrogenesis/gliff: both change upstream's code, not #47's. Mac and #80/#98-based features wait for those PRs upstream.

### 2026-11-12 — #119 kept, without the Mac; upstream icon declined
`ssh_command` adds `accept-new` only with no askpass helper (`target.askpass.is_none()`): the Mac client keeps its fingerprint prompt, and skips the `ssh -G` call. Test `an_askpass_helper_keeps_the_host_key_question`. #137's icon declined by the user. Upstream sync merged into `acrogenesis/macos-client-host`.

### 2026-11-12 — Synced with upstream gliff 0.4.3 (merge/upstream-0.4.3)
Merged omacom/main (0.4.2: #119 `StrictHostKeyChecking=accept-new` unless the SSH config sets it, via `ssh -G`; 0.4.3: #137 icon). Conflicts: `ssh.rs` (both kept: the fork's `remote_command`/`shell_word`/`command_line` and upstream's `host_key_checking_is_default`), `pkgbuild/gliff.svg` (kept deleted: the fork ships its own PNG icon). Workspace crates now 0.4.3 in Cargo.lock. Checks pass here (fmt, clippy Linux and macOS, settings/transport tests, linux-root-check).

### 2026-11-09 — Merged feature/mac-host-speakers, feature/mac-system-shortcuts, feature/info-position
Into `acrogenesis/macos-client-host`, on request (system shortcuts tested; Host speakers on a Mac host and the Connection Info corner still being tested). Conflicts only in this log.

### 2026-11-09 — Connection Info corner (feature/info-position)
Settings ▸ General ▸ Connection Info: Top Left (default), Top Right, Bottom Left, Bottom Right. Top-level `info_position` in config.toml (gliff-settings `Store::info_position`, `INFO_POSITIONS`; absent for the default), sent in `app_settings`; the viewer's `InfoOverlay.corner` places every tab's panel at once. Settings window 910 pt tall. Testing pending.

### 2026-11-09 — Mac viewer: system shortcuts go to the machine (feature/mac-system-shortcuts)
Reported (Mac client → Linux host): some shortcuts acted on the Mac. Cause: only an in-app key monitor, which never sees macOS's global hotkeys (⌘Tab, ⌘Space, Spaces/Mission Control, screenshots…). Now, while a tab has the keyboard (active, hovering, not released), `SystemShortcuts.hold` turns them off via the private `CGSSetGlobalHotKeyOperatingMode` (looked up with dlsym; checked every 0.15 s and restored on leave, Shift+Esc, focus loss, quit), and with Accessibility a session keyboard event tap (`App.installKeyTap`) forwards anything else. First test 2026-11-09: working as intended; user watching for further issues.

### 2026-11-04 — Host speakers on a Mac host: fallbacks and a log
Reported: the Mac host still played. The Linux client does pass `--mute-local-audio`. Possible causes: the Mac not rebuilt, an output with no main-element mute, or no software control at all (HDMI/DisplayPort). HostSpeakers now tries mute on the main element, then channels 1–2, then volume 0 (main, then channels) and restores the saved values; the marker is JSON with what changed; every step goes to `~/Library/Logs/Gliff/host-speakers.log`. Testing pending.

### 2026-11-04 — Host speakers on a Mac host (feature/mac-host-speakers)
Reported (Linux client, Mac host): sound plays on both ends; the client's speaker button mutes only the client, as designed. Mac → Linux sound is now tested. Built the missing Mac host mute: the `audio` command carries `mute_local` (`--mute-local-audio`); the capture helper mutes the default output (CoreAudio `kAudioDevicePropertyMute`) while sound is on and restores it on off, EOF and exit; a marker restores after a kill. Testing pending.

### 2026-11-04 — Guard: scripts/linux-root-check.sh (0fe66b1)
The makepkg/doas fix is tested (user). New check, in `scripts/check.sh` and the Arch job of `fork-builds.yml` (1.1.0): rules over `bin/` and the Makefile (no makepkg -s/-i/-r, no sudo/doas/su, pacman -S/-U/-R only after gliff_root; the rules are self-tested on samples), `gliff_auth_tool` order with stub tools and makepkg.conf files (`GLIFF_ETC_MAKEPKG_CONF`, linux-install.sh 1.2.0), and `bin/package-linux` with stand-ins (a missing dependency goes through GLIFF_AUTH; makepkg only builds). Putting `makepkg -fs` back fails two checks. docs/development.md states the rule.

### 2026-11-04 — Linux build: build dependencies through gliff_root, not makepkg -s
Reported: a doas error building on Linux, as on 2026-10-31. That fix moved only the install (pacman -U) to `gliff_root`; `bin/package-linux` still ran `makepkg -fs`, which installs missing build dependencies with its own root tool ("doas: Authentication required" without PACMAN_AUTH). package-linux 1.2.0 lists them (`makepkg --printsrcinfo`, `pacman -T`) and installs them with `gliff_root pacman -S --needed --asdeps`, then runs `makepkg -f`. Tested 2026-11-04: fixed.

### 2026-11-04 — CI release build-3c21faa38975
Run 41779975452 on 3c21faa passed (Mac arm64 and Intel checks and packages, Arch); pre-release `build-3c21faa38975` with the three packages and checksums.

### 2026-11-04 — Fix: Swift checks failed in CI (Capture not Sendable)
The Fork builds run on 2e6590d failed in the Mac checks: `scripts/macos-keyboard-layout-check.py` builds Gliff.swift with `-warnings-as-errors`, and the Mac host sound change captured `self` (Capture) in a `@Sendable` main-queue closure. Capture is now `@unchecked Sendable` (it already runs on several queues). The Arch job passed.

### 2026-11-04 — Merged feature/mac-host-sound-info and feature/ssh-user-settings-tabs
Tested: Mac host sound (Mac → Mac), Decode, Connection Info, one menu bar at launch, Connect in Settings with the connection window open, cancel at launch following Quit on last window, SSH user, Settings + / −, Connect to an open tab, the + sheet, build ID. Fast-forwarded into `acrogenesis/macos-client-host`.

### 2026-11-04 — Connection window +: the Settings sheet
Reported: the connection window's + silently used the SSH Address field, so it looked broken. It now opens the same Add a Machine sheet as Settings (filled in from the field when it holds an address), then selects the new machine, fills it in below and says "Added …". Tested 2026-11-04.

### 2026-11-04 — SSH user, Settings + / −, Connect to an open tab, build ID, screenshots (feature/ssh-user-settings-tabs)
Shared `ssh_user` (gliff-settings 1.1: `valid_ssh_user`, `Resolved::ssh_address`; command lines show `user@host`); rows in both Settings windows; mesh rows take the user of a known `user@host` (`mesh::known_user`, Swift `knownUsers`). Mac Settings: + / − (`Shared::add_machine`, `machine_add` / `machine_remove`); Connect shows an open tab (`OpenTab`, `Hub::focus`). Build ID lag fixed (build.rs 1.3.0, build-id.sh 1.1.0). Mockups: address autocomplete, Reconnect, File/Window tab commands; Machine menu (Show Connection Info) and Settings (SSH user, + / −) updated. Sound, Decode and Connection Info marked tested. Branched from `feature/mac-host-sound-info` (not merged yet).

### 2026-11-04 — Mac: cancelling the launch connection window follows Quit on last window
Before, it always quit (no viewer existed yet). Now the viewer is running: on, Gliff quits; off (default), it stays open with no window (⌘T or the Dock icon). Tested 2026-11-04.

### 2026-11-03 — Mac: one menu bar at launch, Connect in Settings works with the connection window open
Reported: two menu bars at launch, Connect missing in Settings, Connect doing nothing. Cause: with no tabs to reopen, the launch connection window and its Settings ran as stand-alone helpers (own "Gliff Edit" menu, no Connect); with tabs reopened they ran in the viewer. And the app loop waited on an open connection window, so Settings ▸ Connect queued until it closed. Fix: the viewer starts idle and the connection window always opens in it; the connection window runs as a task beside the app loop, and Connect closes it and opens the machine. macOS Rust now also type-checked here (cross clippy for aarch64-apple-darwin with stub compilers).

### 2026-11-03 — Mac host sound, Decode in Settings, Connection Info (feature/mac-host-sound-info)
Mac host: ScreenCaptureKit audio (48 kHz stereo, own process excluded) while the client wants sound (`audio` command → `capturesAudio`), kind 7 PCM to `host_audio.rs` (Opus, numbered, lossy queue via `Writer::offer`), `FEATURE_AUDIO` offered; `--mute-local-audio` accepted. Settings ▸ Decode (`decode`: auto/gpu/cpu, reconnects). Connection Info: `info.rs` meter (fps, Mbit/s, decode ms, ping RTT, stream, tiers, sound buffer) sent each second as `connection_info`; the viewer's translucent overlay adds client/viewer CPU (`proc_pid_rusage`). Rust clippy/fmt clean here; meter and Opus tests run here; Swift not compiled here.

### 2026-11-03 — Private screen with a Mac host: tested
Choosing Private screen for a Mac host shows the Mac server's refusal as a warning; the follow-up is ticked.

### 2026-11-03 — First CI release run passed
"Fork builds" run 41574690995 (`make release-ci` on c331ac1): checks and packages passed on macos-15, macos-15-intel and Arch; pre-release `build-c331ac1b2d81` holds the arm64 and x86_64 Mac ZIPs, the Arch package and their `.sha256`. Installing from it (`make install-release TAG=build-c331ac1b2d81`) is the remaining test. README and ForkNews status updated.

### 2026-11-03 — Screenshots: connection and Settings windows redrawn
Rendered mockups (HTML + Playwright, `docs/images/src/`: window.css, outline.js, connect-window.html, settings-window.html; render.py 1.1.0 takes a size) replace the two older shots. Connection window: mesh peers labelled (ts.net)/(rayfish), offline row, show-offline checkbox. Settings: Connect, Reconnect, Host speakers, Command line, General ▸ quit on last window. README and ForkNews captions and alt text updated.

### 2026-11-03 — README: mesh machines throughout
Status row for mesh machines; the detailed note covers the labels, online-only lists, the offline checkbox and `gliff --mesh`; Use shows the `--mesh` commands; "If something does not work" points to `gliff --mesh --offline` and `gliff-enable-discovery`. ForkNews matches.

### 2026-11-03 — Merge `feature/mesh-peers`; `gliff --mesh` as a table
Mesh peers, labels, online-only lists, the offline checkbox and `--offline` confirmed on both clients. `gliff --mesh` now prints a table (HOSTNAME, IP, SOURCE, ADDRESS, STATE; sorted by hostname, IP, source) and each source's outcome; `--json` gives the JSON (now with `ip`). Shared `mesh::render_table` / `render_json`; `MeshPeer.ip`. No-fast-forward merge into the working branch.

### 2026-11-03 — Mesh peers: `--mesh --offline`; "Show offline machines I've connected to"
`gliff --mesh` lists online machines only; `--offline` adds the rest. Both connection lists gain a "Show offline machines I've connected to" checkbox: on, offline mesh peers that are known machines (`machines`, with or without `user@`; `mesh::is_known`) are listed, marked offline; off removes them. Saved as the top-level `mesh_show_offline` (Store and the Linux Config), so both clients share it. The Mac window now receives every peer (`discover_all`) and filters.

### 2026-11-03 — Mesh peers: online machines only
Tailscale keeps switched-off, expired and removed machines in its status, and one that no longer exists still showed. The lists (Mac window, Linux menu) now show only online peers; a Tailscale peer with an expired key counts as offline; `gliff --mesh` still lists every peer with its state.

### 2026-11-03 — Mesh peers: Tailscale found on the Mac; short labels; `gliff --mesh`
First test: no Tailscale machines in the Mac list. Cause: the Mac's Tailscale CLI is Tailscale.app's binary, which opens the app instead of answering unless it looks run from a terminal; every query now sets `TAILSCALE_BE_CLI=1` (Tailscale's documented switch), with a regression test. Computer column: `hostname (local)`, `hostname (ts.net)`, `hostname (rayfish)` (Linux menu the same). New `gliff --mesh` on both clients prints each source's program, outcome (ok, not installed, timed out, failed with its first stderr line, not JSON) and peers.

### 2026-11-02 — Mesh VPN machines: Tailscale/Headscale and Rayfish (`feature/mesh-peers`)
`gliff_transport::mesh`: runs `tailscale status --json` (Linux and macOS peers; MagicDNS name, else first IP; Headscale uses the same client) and `ray status --json` (each network's peers as `HOST.NETWORK.ray`, else IPv6; offline only after a failed reach), each with a 4 s timeout, found on PATH or their usual places (Tailscale.app, Homebrew, ~/.local/bin); addresses checked like the connection window's; JSON that is not the expected status (another `ray`) yields nothing. Mac: the connection window lists them after the Bonjour computers (`mesh_peers`; Refresh sends `refresh_mesh`). Linux: a mesh menu button in the address bar, filled when it opens; choosing a peer connects. Tests: both parsers, address checks, missing programs, the Mac command. Clippy (Linux, stubbed libraries) and rustfmt clean.

### 2026-11-02 — README: table of contents
A Contents list (every `##` and `###` heading, GitHub anchors) after the introduction, before "New in this fork".

### 2026-11-02 — README: build from source for this fork
Install now starts with "Build from source (this fork)": clone LaurentFough/gliff, then macOS (`xcode-select --install`, rustup, `make macos`) and Arch/Omarchy (`base-devel git`, `make install`, `gliff-enable-discovery`). The OPR package is labelled as upstream (without the fork's features); the old `git clone omacom/gliff` source build is gone; macOS and Arch details have their own headings.

### 2026-11-02 — README brought in sync
Fork features: auto-reconnect on both settings windows, shared settings rows, checks (Rust version check, toolchain pin, Linux clippy) and fixes (doas installs, discovery hint); status rows for build-once installs, Host speakers / Linux Reconnect, the Command line, CI releases (not run yet) and Intel packages (untested). Detailed notes: CI releases, Rust version, Linux root installs, screenshots and plans. ForkNews matches. The Settings screenshot predates Host speakers and the Command line.

### 2026-11-02 — Merge `feature/command-preview`
Tested on both clients: the Command line section, Copy, the client and server lines. No-fast-forward merge into the working branch.

### 2026-11-01 — Command line in Settings (`feature/command-preview`)
`gliff_settings::command` (client line: `RUST_LOG=info gliff` with every option that has a flag; `shell_word` quoting) and `gliff_transport::ssh_command_line` (the exact ssh argv `spawn_ssh` runs, without the GUI askpass). Mac: `settings::server_args` shared by the session and Settings; `settings_state` carries `commands` per machine and `defaults_commands`; Settings gains a Command line section (selectable, monospaced, Copy). Linux: `server_args_for`; settings window gains a Command line group (selectable subtitles, copy buttons) through `Env::commands`. Both clients: `--mute-host-speakers`. Checked here: tests for gliff-settings and gliff-transport pass; clippy -D warnings on gliff, gliff-settings, gliff-transport, gliff-macos (Linux, stubbed system libraries) passes; rustfmt clean.

### 2026-11-01 — Merge `feature/settings-reconnect-speakers`
Tested on Linux and the Mac: the Reconnect switch in the Linux settings window, and Host speakers on both clients. Includes the Linux clippy fixes (also cherry-picked earlier as `7648e09`).

### 2026-11-01 — Auto-reconnect in the Linux settings window; Host speakers setting (`feature/settings-reconnect-speakers`)
New shared setting `mute_host_speakers` (gliff-settings; default off; `Resolved::server_flags` adds `--mute-local-audio`), used by both clients' server arguments. Linux settings window: Sound (mute the machine's speakers) and Reconnect (`auto_reconnect`) groups. Mac Settings: a Host speakers row; a change reconnects (`settings::change`). Tests: model, field names, Mac edit and change. README, docs/macos.md, docs/settings.md. Not compiled here.

### 2026-11-01 — Linux → Linux sound tested
Sound from a Linux host to a Linux client works on the working branch. README / ForkNews status updated.

### 2026-11-01 — Linux: #98 settings and auto-reconnect tested
#98's settings window on the Linux client, and `auto_reconnect = false` on Linux (not reopened, not retried), confirmed working. README / ForkNews status updated.

### 2026-11-01 — Releases built by CI (`feature/ci-releases`)
`.github/workflows/fork-builds.yml` (manual: Actions ▸ Fork builds, or `make release-ci`): checks and `bin/package-macos --development` on macos-15 and macos-15-intel; checks and `bin/package-linux` in an Arch container as a non-root build user; one pre-release `build-COMMIT12` with every package and `.sha256`. `bin/release-ci` (dispatch, find the run, watch it; refuses a dirty or unpushed branch); `install-*-release` also pick `build-*` releases; Makefile 0.6.0 `release-ci`. Upstream's `ci.yml` untouched. Workflow YAML and shell syntax checked here; not run yet.

### 2026-10-31 — Merge `feature/linux-packages` (build once, install on other Arch/Omarchy machines)
Tested on Arch/Omarchy: `make install` (and the skip on a second run, through doas), `make package`, `make install-package`, releases. No-fast-forward merge; README / ForkNews marked tested.

### 2026-10-31 — Linux packages: install through doas (`feature/linux-packages`)
First test: the build worked, `make install` failed at makepkg's install step with "doas: Authentication required" (makepkg exit 14). `bin/install` now builds with `bin/package-linux` and installs with `bin/install-linux-package`, whose root step (`gliff_root`) picks `GLIFF_AUTH`, else `makepkg.conf`'s `PACMAN_AUTH`, else sudo, doas or su, and runs it on the terminal. README says so.

### 2026-10-31 — Build once, install on other Arch/Omarchy machines (`feature/linux-packages`)
Intel Mac builds deferred (that Mac runs Omarchy). New: `bin/package-linux` (pacman package with `/usr/share/gliff/build-id`, renamed `gliff-VER-linux-ARCH-COMMIT.pkg.tar.zst`, plus `.sha256`), `bin/install-linux-package` (checksum, name, arch, skip same build, `sudo pacman -U`), `bin/release-linux` / `bin/install-linux-release` (`linux-COMMIT` pre-releases via gh, curl fallback); `bin/install` skips an unchanged clean build on Arch; `gliff_build_id` moved to `bin/lib/build-id.sh` (shared), Linux helpers in `bin/lib/linux-install.sh`; PKGBUILD writes the build ID; Makefile 0.5.0 dispatches `package` / `install-package` / `release-upload` / `install-release` by OS (`PKG=` on Arch). README procedure and targets updated. Shell syntax checked here; not run on Arch yet.

### 2026-10-31 — Merge `feature/macos-install-reuse` (build once, install on other Macs)
#3 tested on the Mac: `make install` skips an unchanged build, `make package` / `make install-package`, `make release-upload` / `make install-release`. README: an "Other Macs: build once" procedure under Install and a fork note; docs/macos.md: notes (the other Mac needs a clone, checking the build ID, removing a release). No-fast-forward merge into the working branch; delete the branch on the fork when convenient.

### 2026-10-31 — `feature/macos-install-reuse` brought up to date; one build ID
Merged the working branch into it (conflicts in README, ForkNews, ToDone resolved). `bin/build-macos-app` now computes the build ID before `cargo build` and exports it as `GLIFF_BUILD_ID`, so About Gliff and `Info.plist`'s `GliffBuildID` are the same string; build.rs's own fallback uses the same form (`COMMIT[-dirty]+ARCH`, 12-digit commit, `arm64`).

### 2026-10-31 — Fork housekeeping done; Rust toolchain pinned (`adf8813`)
Default branch is now `acrogenesis/macos-client-host`; the ten merged branches are gone from the fork (left: the working branch, `main`, `feature/macos-install-reuse`, `archive/gliff-mac-objc2`). `rust-toolchain.toml` (LaurentFough) pins 1.99.0 for rustup users. Upstream: omacom/main has nothing the fork lacks (last: 0.4.1, 2026-10-24); acrogenesis' branch has nothing new.

### 2026-10-31 — ToDone audit
State and branch tables brought up to date (open `feature/macos-install-reuse`; ten merged branches to delete). Features added gains one app on the Mac, quit on last window, About, discovery hint, the Rust version check and screenshots. Pending gains Build and release (#3, Intel, Linux packages, CI releases, previously only on the install branch) and Ideas (Tailnet list, Connect to an open tab, Connect at launch, launch window in the viewer, missing screenshots, secondary outlines, build ID lag, multi-client levels).

### 2026-10-31 — Plan docs moved to `docs/feature-future/`
`ios-ipados-plan.md` and `multi-client-plan.md` now live in `docs/feature-future/`; links in the README, ForkNews, the backlog and their frontmatter `url` updated (older log entries keep the paths of their day).

### 2026-10-31 — Plan doc: several clients on one desktop
`docs/multi-client-plan.md`: what already works (one server per connection), what breaks (`--mute-local-audio` restore, pointer contention, no viewer notice), levels 0–3 with estimates, a Level 0 checklist and the decisions. Linked from the README, ForkNews and the backlog; for later.

### 2026-10-31 — Merge `feature/macos-panels-in-viewer` into the working branch
All hand tests passed (New Tab sheet/window, About, Quit on last window on and off, Connect from Settings). No-fast-forward merge; README fork notes, the shared list and status table (README and ForkNews.md) updated.

### 2026-10-31 — `feature/macos-panels-in-viewer`: automated checks pass on the Mac
`scripts/check.sh` (fmt, clippy, tests, native checks) and `scripts/macos-picker-check.py` pass (after `91d146b`, clippy `while_let_loop`). Hand tests: all passed (2026-10-31).

### 2026-10-31 — New Tab rule corrected; Connect from Settings (`feature/macos-panels-in-viewer`)
New Tab's sheet/window rule inverted as requested: a sheet over a tab without a live session; a window over a connected tab or with no tab. Settings gains Connect (and double-click on a machine), sent as the app event `connect_machine`; the client opens a new tab with the machine's settings.

### 2026-10-31 — New Tab sheet or window; About Gliff; Quit on last window (`feature/macos-panels-in-viewer`)
Panels and list resizing tested on the Mac. New Tab: a sheet only over a tab showing a connected machine, else its own window. About Gliff in every Gliff menu (version from the client; build ID from build.rs: commit, `-dirty`, arch, or `GLIFF_BUILD_ID`). New app-wide setting `quit_on_last_window` (gliff-settings `Store`, default off) in Settings ▸ General; the client sends it to the viewer (`app_settings`); off keeps Gliff open with no windows (Dock icon or ⌘T reopens the connection window). `check.sh` now stops early on a Rust older than `rust-version`.

### 2026-10-30 — Connection and settings windows inside the viewer; list resizing (`feature/macos-panels-in-viewer`)
New `panel.rs`: the connection ("choose") and settings windows open in the running viewer (`open_panel`, routed by window id like tabs) and fall back to their own helper process when no viewer runs. Swift: `PanelWindow`; the picker and settings window split into build/handle so both modes share them; New Tab's picker is a sheet; viewer gains an Edit menu. Picker layout: the nearby list hugs least and its height is a minimum, so it takes a taller window's height. `scripts/macos-picker-check.py` checks both (LAYOUT, PANELS). Not compiled here (no Swift, no crates.io): run `scripts/check.sh` and the picker check.

### 2026-10-30 — Tabs caption clarified
The screenshot shows two tabs; the caption now says any number of tabs (connections) is supported.

### 2026-10-30 — Discovery resolved: hosts were not advertising
Cause: `gliff-discovery` not running on the Linux hosts (no code fault on the Mac). The Arch package's install hook now tells you to run `gliff-enable-discovery`; docs/macos.md "When nothing is found" leads with it; status rows updated.

### 2026-10-30 — Screenshot: connection window with known machines
The sidebar (search, list, + / −) and the autocompleting SSH Address field outlined; host name replaced with a placeholder.

### 2026-10-30 — Screenshots: red outlines, one per tab
Outlines are now macOS systemRed (#FF3B30); the tabs shot has one box per tab (per connection).

### 2026-10-30 — Fix: screenshots not shown
`.gitignore` ignores `*.png`, so the three images were never committed; `docs/images/*.png` is now an exception. Screenshots captions shortened.

### 2026-10-30 — Screenshots in the README and ForkNews
Tabs and Settings ▸ Reconnect screenshots (host names, IPs and the home path replaced with placeholders, EXIF dropped), and a Machine menu mockup drawn to match `Gliff.swift` (`docs/images/src/`). New features outlined in 2 pt blue. Same Screenshots section in both files.

### 2026-10-30 — README and ForkNews brought up to date
README fork notes gain known machines, per-machine auto-reconnect, the Window menu's tab commands, `make distclean`, the project `.gitignore` and a link to the iOS plan. The shared list and status table (README and ForkNews.md) add the same. Discovery pinned.

### 2026-10-30 — Merge known machines and per-machine auto-reconnect into the working branch
No-fast-forward merge of `feature/machines-and-auto-reconnect` (which holds `feature/macos-picker-machines`): the connection window's known-machines sidebar with + / − and autocomplete, and the shared `auto_reconnect` setting. Both tested on the Mac. Discovery: `dns-sd` on the Mac sees no `_gliff._tcp` either, so the advertisements never reach it.

### 2026-10-30 — T5 retested: Merge All Windows works
Every tabs (T1–T9) and reconnect (R1–R5) check now passes.

### 2026-10-30 — Mac tabs and reconnect tested; Window menu gains the tab commands
Tabs T1–T4 and T6–T9 and reconnect R1–R5 passed. T5 failed: no Window ▸ Merge All Windows, because AppKit does not add its tab commands to a menu built in code. The Window menu now lists Show Previous/Next Tab (⌘{ ⌘}), Move Tab to New Window, Merge All Windows and Show Tab Bar; retest pending.

### 2026-10-30 — Add/forget machines; per-machine auto-reconnect (`feature/machines-and-auto-reconnect`)
The known-machines list and autocomplete tested OK. Added + / − to the picker sidebar (`Store::forget`, as Linux's Forget) and a shared `auto_reconnect` setting: Machine ▸ Reconnect Automatically and a Settings row on the Mac; off skips launch reopen and drop retries, on both clients; changing it never reconnects. Tests: model, store forget, menu setting, picker rules.

### 2026-10-30 — Fix: the connection window's sidebar did not compile
`make check` on `feature/macos-picker-machines`: `#selector(connect)` for the sidebar's double-click came after the local `connect` button, which Swift refuses ("cannot refer to variable 'connect'"). Now `#selector(ComputerPicker.connect(_:))`.

### 2026-10-30 — Connection window: known machines and autocomplete (`feature/macos-picker-machines`)
Sidebar of past machines (search, choose, double-click to connect) and inline autocomplete of the SSH address from the config's `machines`, also in File ▸ New Tab. Discovery not finding hosts: the browse code matches what Linux advertises; docs/macos.md gains "When nothing is found" (dns-sd, Local Network permission incl. terminal launches, Avahi, LAN-only mDNS).

### 2026-10-30 — Build once, install on other Macs (`feature/macos-install-reuse`)
Build ID in the app; `make install` skips unchanged builds; `make install-package` (checksum, quarantine, local re-sign); `make release-upload` / `make install-release` via GitHub Releases; shared `bin/lib/macos-install.sh`; Makefile 0.4.0; docs/macos.md "Build once, install on other Macs". Shell syntax checked here; nothing run on a Mac yet.

### 2026-10-30 — Mac tabs: several connections at once tested
Several machines connected at the same time, each in its own tab, work as implemented. ForkNews.md and the README's fork features and status now say so; the remaining tab checks (sound following the visible tab, drag and merge, Machine menu, clipboard, restore at launch) and Mac reconnect stay under Deferred testing.

### 2026-10-29 — `make distclean` (Makefile 0.3.0)
Removes everything `.gitignore` ignores (`git clean -Xd`: `target/`, stray logs, `.DS_Store`, `patch/`), nothing tracked. Lists it first and asks; `FORCE=1` skips the question and is required without a terminal. README make table updated.

### 2026-10-29 — Project `.gitignore`; iOS plan in docs (`907e2ed`)
`.gitignore` grouped for this workspace: Rust/cargo (Cargo.lock stays tracked), Python, Swift/Xcode, logs, macOS (`.DS_Store` and friends), editors, packaging, and local scratch (`/patch/`, `*.patch`). The old `patch/` files are not committed: each is already in history as a commit (signing, `plutil`, cargo paths, the ssh test), or belongs to the abandoned objc2 `gliff-mac` prototype. Added `docs/ios-ipados-plan.md` (the iOS/iPadOS plan doc, with frontmatter) and a follow-up for it.

### 2026-10-29 — ForkNews.md, and the README's "New in this fork"
The short list of what the fork adds (upstream PRs, its own features, status), now including Mac tabs and reconnect. The README carries the same list near the top, links ForkNews.md and ToDone.md, and its fork notes gain Tabs and Reconnect; "one connection per window" is gone.

### 2026-10-29 — Merge Mac tabs and reconnect into the working branch; testing tabled
No-fast-forward merge of `feature/macos-tabs` (which holds `feature/macos-reconnect`). `make check` passed the Rust tests and the helper compiled; the File menu and New Tab connection window appear. Hands-on testing of tabs and reconnect is tabled (Deferred testing).

### 2026-10-29 — Input check follows tabs (`feature/macos-tabs`)
`make check` on the tabs branch: all Rust tests passed (42 in gliff-macos), the helper compiled, but `scripts/macos-input-check.py` built its viewer from `App.view`/`App.window`, which moved into `Tab`. The harness now builds a `Tab` and registers it with `App.addTab`, and also checks resize events carry the window id.

### 2026-10-29 — Mac: native tabs (`feature/macos-tabs`, on `feature/macos-reconnect`)
One viewer process hosts every connection so macOS groups them as tabs: the bridge gains packet kind 6 (TARGET window) and events carry `"window"`; the Rust `Hub` routes them, and each tab runs the existing session code (`visit`). Tab bar + / File ▸ New Tab opens the connection window; tabs stay connected; only visible tabs play sound; the clipboard follows the active tab; open tabs reopen at launch (`[[open_tabs]]`, closing a tab forgets it). Tests: event routing, open-tabs store, background-tab sound. Not built here.

### 2026-10-29 — Mac: reconnect dead sessions (`feature/macos-reconnect`)
A failed or dropped session shows its error with a Reconnect button. Sessions that had connected retry automatically (5 × 1.5 s, as on Linux); a failed first connect waits, so SSH prompts do not repeat; incompatible servers are never retried (typed `Incompatible` error). Settings and the Machine menu work while waiting. `Retry` rule with unit tests; docs/macos.md.

### 2026-10-29 — Follow-ups: Mac tabs, reconnect for dead sessions
Added to Follow-ups. Mac tabs need one process for all connections, or PR #5's in-process core.

### 2026-10-29 — Merge sound into the working branch; clean up
No-fast-forward merge of `feature/macos-audio` (which holds `merge/pr-80`): #80, Mac sound and `--mute-local-audio`, tested Linux host → Mac (muted on the host, playing on the Mac). Merged branches deleted locally; deleting them on the fork is left to you.

### 2026-10-29 — Host `--mute-local-audio` (`c0fd85a`)
Sound played on both the host's speakers and the client (#80's design). New `gliff-server --mute-local-audio`: mutes the default output via `wpctl` while the client plays sound, only when the recorder links applications directly (PipeWire), follows a new default output every 2 s, restores what it muted on sound off, session end or a fallback recorder, and a detached watchdog unmutes if the server dies. `local_mute.rs` with unit tests on a fake backend. Enable per machine with the server command. README, docs/macos.md.

### 2026-10-29 — Mac viewer plays Linux hosts' sound (`bdc80da`)
Branched from `merge/pr-80`. The Mac client offers `audio`, asks a server that offers it, and plays through #80's `gliff-audio` `Sink` (Opus, jitter buffer, cpal on CoreAudio). New `sound.rs` with tests; Machine ▸ Play Sound; `--no-audio`; the switch is the top-level `muted` key shared with the Linux client (`Store::muted`/`set_muted`, with a test); audio packets over 4000 bytes are refused. Docs: `docs/macos.md`, `docs/settings.md`, README. Not built here.

### 2026-10-29 — Working branch merged into `merge/pr-80` (`5185c1b`)
Clean merge, so the #80 test build includes GPU video and settings. The Mac client now reads past `AudioFrame` payloads (`server_payload`), so a host that sends sound anyway cannot break the stream; with a test. README: #5 listed as ported, GPU video and `make video-check` notes, ToDone.md.

### 2026-10-29 — ToDone.md added
This running report.

### 2026-10-29 — Merge GPU video into the working branch (`354e80d`)
No-fast-forward merge of `feature/macos-gpu-video`, with no conflicts.

### 2026-10-29 — GPU video check and benchmark (`f4803db`)
`scripts/macos-video-check.py`, `examples/video_fixture.rs`, `make video-check`. PASS on all four cases.

### 2026-10-28 — GPU video decode in the Mac viewer (`9ebc641`)
VideoToolbox + Metal, ported from #5, with the CPU fallback and `--video cpu`. ADR 0001 written.

### 2026-10-28 — PR #80 merged on a test branch (`11d1587`, `b1ab0d8`)
Sound from Linux hosts; the Mac client and host turn audio off. README fork notes grouped by topic.

### Earlier — settings, Makefile, signing (`35fde42` … `7d15374`)
- `35fde42`, `b9e2bdb`, `e259d5d`: local signing and install fixes.
- `328badd`: ssh test isolation.
- `6ba1339`, `2bfb7b8`: the Makefile and `make macos`.
- `436ab7b`: README.
- `9bd7870`: merge of #98.
- `f41e583`, `3e19383`, `7d15374`: per-machine settings on the Mac.

## References

```bibtex
@misc{gliff_upstream,
  title        = {omacom/gliff: Hyprland remote desktop over ssh},
  author       = {{omacom}},
  howpublished = {\url{https://github.com/omacom/gliff}}
}
@misc{gliff_fork,
  title        = {LaurentFough/gliff: macOS fork},
  author       = {LaurentFough},
  howpublished = {\url{https://github.com/LaurentFough/gliff}}
}
@misc{gliff_pr47,
  title        = {omacom/gliff pull request 47: macOS client and host},
  author       = {{acrogenesis}},
  howpublished = {\url{https://github.com/omacom/gliff/pull/47}}
}
@misc{gliff_pr5,
  title        = {omacom/gliff pull request 5: native macOS client},
  author       = {Heinemeier Hansson, David},
  howpublished = {\url{https://github.com/omacom/gliff/pull/5}}
}
@misc{gliff_pr98,
  title        = {omacom/gliff pull request 98: settings window and per-machine tab menu},
  author       = {{omacom}},
  howpublished = {\url{https://github.com/omacom/gliff/pull/98}}
}
@misc{gliff_pr80,
  title        = {omacom/gliff pull request 80: sound from Linux hosts},
  author       = {{omacom}},
  howpublished = {\url{https://github.com/omacom/gliff/pull/80}}
}
```
