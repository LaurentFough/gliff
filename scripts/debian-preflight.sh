#!/usr/bin/env bash
#= ==========================================================================
#= debian-preflight.sh — read-only checks before installing Hyprland (from
#= trixie-backports) and gliff's build dependencies on a Debian 13 desktop
#= you depend on, such as ParrotOS 7 with KDE Plasma.
#= Version: 1.4.0
#=   1.4.0: after Hyprland is installed: reads its installed version, and the
#=          session entry is expected; VA-API checked on the render node
#=          (vainfo --display drm, as gliff uses it), not the current display;
#=          user services a package enables are a WARN (they start in every
#=          graphical session, Plasma's too); /etc/xdg files only flagged
#=          where Plasma or GTK/Qt apps read them; writes plasma-guard.sh
#=          (keeps flagged autostart entries and user services out of Plasma;
#=          --undo removes what it added).
#=   1.3.0: hyprland-guiutils with Hyprland (it asks for it at first login);
#=          the look inside also flags files that change every session,
#=          Plasma's included (/etc/profile.d, /etc/environment.d,
#=          Xsession.d, /etc/xdg outside autostart, display manager config)
#=          and dpkg diversions.
#=   1.2.0: a source that fails to update is a WARN (it gives apt no packages,
#=          so it cannot be part of the plan); FAIL only if the plan itself
#=          does not resolve. install.sh carries on past those sources and
#=          still stops if apt's plan differs from the preflight's.
#=   1.1.0: no Recommends by default (--with-recommends to keep them);
#=          backports only added when the plan takes a package from it;
#=          looks inside the planned packages for desktop autostart entries,
#=          system services they enable, alternatives and setcap;
#=          shows apt update's errors in the log.
#=
#= It changes nothing on the system: no sudo, no package installs, no edits
#= under /etc. apt runs with its own lists and cache in a temporary folder,
#= reading the real dpkg status, so its simulation is exactly what
#= `sudo apt install` would do with the same sources and pin.
#=
#= Checks, each PASS / WARN / FAIL:
#=   1. the system is Debian 13 / ParrotOS 7 (trixie-based);
#=   2. trixie-backports can be read (signed by the Debian archive key);
#=   3. Hyprland from backports with a pin that allows ONLY the Hyprland
#=      family from backports: what apt would install, upgrade or remove.
#=      A removal, or an upgrade taken from backports, FAILS: that is how a
#=      backport could change libraries Plasma uses;
#=   4. gliff's build dependencies (Debian main) the same way;
#=   5. the desktop: display manager, the current session, the portals;
#=   6. the GPU: a render node, VA-API H.264, Vulkan (what gliff uses);
#=   7. disk space for the Rust toolchain and the build;
#=   8. rollback: a snapshot tool, and the package list saved before.
#= It writes, under OUT (default ~/gliff-preflight): the log, the apt
#= simulations, the pin and source files to install if it passes, the exact
#= install and rollback commands, and `dpkg --get-selections` as it is now.
#=
#= Usage: scripts/debian-preflight.sh [-o OUT] [-x "PKG …"] [--with-recommends] [--no-scan] [--self-test] [-h]
#=   -o OUT         output folder (default ~/gliff-preflight)
#=   -x "PKG …"     also simulate these (e.g. "distrobox podman")
#=   --with-recommends  let apt add Recommends (on ParrotOS that brings the
#=                  whole parrot-desktop-hyprland desktop: bar, file manager…)
#=   --no-scan      don't download the planned packages to look inside them
#=   --self-test    test the simulation parser on built-in samples, then exit
#= Exit: 0 all PASS, 2 warnings only, 1 a FAIL (do not install).
#= Logging: stdout and OUT/preflight-<time>.log.
#= Refs: apt-get(8) -s, apt_preferences(5), https://backports.debian.org/Instructions/
#= ==========================================================================
set -euo pipefail

OUT="$HOME/gliff-preflight"
EXTRA=""
SELF_TEST=0
RECOMMENDS=0
SCAN=1
#= The packages the pin lets come from backports: Hyprland and its own
#= libraries (aquamarine, hyprutils, hyprlang, hyprcursor, hyprgraphics…).
ALLOW_GLOBS="hypr* libhypr* aquamarine* libaquamarine* xdg-desktop-portal-hyprland hyprwayland-scanner"
SERVER_PKGS="hyprland hyprland-guiutils xdg-desktop-portal-hyprland"
#= gliff's build dependencies on Debian (PKGBUILD depends/makedepends).
BUILD_PKGS="build-essential pkg-config cmake nasm git curl python3 libgtk-4-dev libadwaita-1-dev libva-dev libdrm-dev libgbm-dev libvulkan-dev libwayland-dev libxkbcommon-dev libasound2-dev libdbus-1-dev openssh-client avahi-daemon mesa-vulkan-drivers mesa-va-drivers vainfo vulkan-tools"
BACKPORTS_LINE_KEY=/usr/share/keyrings/debian-archive-keyring.gpg

PASS=0 WARN=0 FAIL=0
UPDATE_ERR=0
GUARD_AUTOSTART=()
GUARD_USER_UNITS=()
GUARD_SYS_UNITS=()
LOG=/dev/null

usage() { sed -n 's/^#= \{0,1\}//p' "$0" | sed -n '/^Usage:/,/^Logging:/p'; }

while [ $# -gt 0 ]; do
    case "$1" in
        -o) OUT=${2:?-o needs a folder}; shift 2 ;;
        -x) EXTRA=${2:?-x needs package names}; shift 2 ;;
        --self-test) SELF_TEST=1; shift ;;
        --with-recommends) RECOMMENDS=1; shift ;;
        --no-scan) SCAN=0; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown option: $1" >&2; usage >&2; exit 64 ;;
    esac
done

log() { printf '%s\n' "$*" | tee -a "$LOG"; }
pass() { PASS=$((PASS + 1)); log "PASS  $*"; }
warn() { WARN=$((WARN + 1)); log "WARN  $*"; }
fail() { FAIL=$((FAIL + 1)); log "FAIL  $*"; }
section() { log ""; log "== $*"; }

#= ---- the simulation parser (apt-get -s output) ---------------------------
#= Lines: "Inst pkg (new rel [arch])" new, "Inst pkg [old] (new rel [arch])"
#= upgrade, "Remv pkg [old]" removal. Prints "KIND<TAB>PKG<TAB>OLD<TAB>NEW<TAB>REL".
parse_sim() {
    awk '
        /^Remv / { pkg=$2; old=$3; gsub(/[][]/, "", old); print "remove\t" pkg "\t" old "\t-\t-"; next }
        /^Inst / {
            pkg=$2; old="-"; rest=$0
            if ($3 ~ /^\[/) { old=$3; gsub(/[][]/, "", old) }
            # "(NEW REL… [arch])": portable awk (Debian uses mawk).
            new="?"; rel="?"
            i=index(rest, "("); after=substr(rest, i + 1); j=index(after, " [")
            if (i && j) {
                inner=substr(after, 1, j - 1)
                sp=index(inner, " ")
                if (sp) { new=substr(inner, 1, sp - 1); rel=substr(inner, sp + 1) } else { new=inner }
            }
            print (old == "-" ? "install" : "upgrade") "\t" pkg "\t" old "\t" new "\t" rel
        }
    ' "$1"
}

#= allowed PKG: is it in the Hyprland family the pin lets through?
allowed() {
    local p=$1 g
    for g in $ALLOW_GLOBS; do
        # shellcheck disable=SC2254 # a glob on purpose
        case "$p" in $g) return 0 ;; esac
    done
    return 1
}

#= judge SIMFILE WHAT: PASS / WARN / FAIL for one simulation.
judge() {
    local sim=$1 what=$2 parsed kind pkg old new rel n_new=0 bad=0 stale=0
    parsed=$(parse_sim "$sim")
    if grep -q '^E: ' "$sim"; then
        fail "$what: apt cannot resolve it: $(grep '^E: ' "$sim" | head -n 3 | tr '\n' ' ')"
        { grep -E '^ [^ ].*: (Depends|PreDepends|Conflicts|Breaks)' "$sim" || true; } | head -n 10 | while read -r l; do log "        $l"; done
        return
    fi
    while IFS=$'\t' read -r kind pkg old new rel; do
        [ -n "$kind" ] || continue
        case "$kind" in
            install) n_new=$((n_new + 1)) ;;
            remove) bad=1; fail "$what: would REMOVE $pkg ($old)" ;;
            upgrade)
                if [[ "$rel" == *backports* ]] && ! allowed "$pkg"; then
                    bad=1; fail "$what: would upgrade $pkg $old → $new from backports (a library the desktop may use)"
                elif [[ "$rel" == *backports* ]]; then
                    log "      ok: $pkg $old → $new (Hyprland family, backports)"
                else
                    stale=1; warn "$what: would upgrade $pkg $old → $new from $rel (a pending Debian update: run 'sudo apt update && sudo apt upgrade' first, then re-run)"
                fi ;;
        esac
    done <<< "$parsed"
    if [ "$bad" = 0 ] && [ "$stale" = 0 ]; then
        pass "$what: only adds $n_new new package(s); nothing upgraded or removed"
    elif [ "$bad" = 0 ]; then
        log "      (besides the pending updates: $n_new new package(s), nothing removed)"
    fi
}

#= session_file PATH: "warn" if a file a package installs is read by every
#= session or by Plasma / GTK / Qt apps in it, "note" if only its own program
#= reads it (e.g. /etc/xdg/Thunar/, /etc/xdg/xfce4/), "" if neither.
session_file() {
    case "$1" in
        ./etc/profile.d/?*|./etc/environment.d/?*|./usr/lib/environment.d/?*|./etc/X11/Xsession.d/?*) echo warn ;;
        ./usr/lib/systemd/user-environment-generators/?*|./etc/lightdm/?*|./etc/sddm.conf.d/?*) echo warn ;;
        ./etc/xdg/autostart/*) echo "" ;;
        ./etc/xdg/mimeapps.list|./etc/xdg/*-mimeapps.list|./etc/xdg/kdeglobals|./etc/xdg/k*rc|./etc/xdg/plasma*) echo warn ;;
        ./etc/xdg/gtk-[34].0/?*|./etc/xdg/qt*ct/?*|./etc/xdg/fontconfig/?*|./etc/xdg/user-dirs*|./etc/xdg/Trolltech.conf) echo warn ;;
        ./etc/xdg/menus/applications.menu|./etc/xdg/menus/plasma-*|./etc/xdg/menus/kde-*) echo warn ;;
        ./etc/xdg/*/) echo "" ;;
        ./etc/xdg/?*) echo note ;;
        *) echo "" ;;
    esac
}

#= judge_autostart FILE PKG NAME: does this autostart entry start in Plasma?
judge_autostart() {
    local only not hidden
    only=$(sed -n 's/^OnlyShowIn=//p' "$1" | head -n 1)
    not=$(sed -n 's/^NotShowIn=//p' "$1" | head -n 1)
    hidden=$(sed -n 's/^Hidden=//p' "$1" | head -n 1)
    if [ "$hidden" = true ]; then
        log "      ok: $2 $3 (Hidden)"
    elif [ -n "$only" ]; then
        case ";$only;" in
            *";KDE;"*) warn "$2: $3 starts in Plasma too (OnlyShowIn=$only)" ;;
            *) log "      ok: $2 $3 only in $only" ;;
        esac
    else
        case ";$not;" in
            *";KDE;"*) log "      ok: $2 $3 (NotShowIn=$not)" ;;
            *) warn "$2: $3 starts in every desktop, Plasma included (remove it or add NotShowIn=KDE in ~/.config/autostart)" ;;
        esac
    fi
}

#= scan_debs SIMFILE LABEL: download the planned packages (into the temporary
#= folder, as you) and look inside: autostart entries, services enabled at
#= install, alternatives, setcap, polkit and udev rules.
scan_debs() {
    local d f pkg post a unit alt pkgs
    pkgs=$(parse_sim "$1" | awk -F'\t' '$1 != "remove" {print $2}')
    [ -n "$pkgs" ] || return 0
    d="$WORK/debs-$2"; mkdir -p "$d"
    # shellcheck disable=SC2086
    if ! ( cd "$d" && "${APT[@]}" -q download $pkgs ) > "$OUT/download-$2-$STAMP.txt" 2>&1; then
        warn "$2: could not download the packages to look inside them (see $OUT/download-$2-$STAMP.txt)"
        return 0
    fi
    local n_auto=0 n_svc=0
    for f in "$d"/*.deb; do
        [ -e "$f" ] || continue
        pkg=$(dpkg-deb -f "$f" Package)
        dpkg-deb -c "$f" | sed -E 's/^([^ ]+ +){5}//; s/ -> .*//' > "$d/list"
        while read -r a; do
            n_auto=$((n_auto + 1))
            dpkg-deb --fsys-tarfile "$f" | tar -xOf - "$a" > "$d/a.desktop" 2>/dev/null || continue
            w0=$WARN; judge_autostart "$d/a.desktop" "$pkg" "${a##*/}"
            [ "$WARN" != "$w0" ] && GUARD_AUTOSTART+=("${a##*/}")
        done < <(grep -E '^\./etc/xdg/autostart/[^/]+\.desktop$' "$d/list")
        local nf=0
        while read -r a; do
            case "$(session_file "$a")" in
                warn) n_auto=$((n_auto + 1)); warn "$pkg: installs ${a#.} (read by every session or by Plasma's apps: read it before installing)" ;;
                note) nf=$((nf + 1)) ;;
            esac
        done < <(grep -E '^\./(etc|usr/lib/environment\.d|usr/lib/systemd/user-environment-generators)/' "$d/list")
        [ "$nf" -gt 0 ] && log "      note: $pkg installs $nf file(s) under /etc/xdg that only its own program reads"
        dpkg-deb --ctrl-tarfile "$f" | tar -xOf - ./preinst ./postinst 2>/dev/null | grep -q 'dpkg-divert' &&
            warn "$pkg: diverts another package's file (dpkg-divert): read its preinst/postinst"
        post=$(dpkg-deb --ctrl-tarfile "$f" | tar -xOf - ./postinst 2>/dev/null || true)
        [ -n "$post" ] || continue
        while read -r unit; do
            n_svc=$((n_svc + 1)); GUARD_SYS_UNITS+=("$unit")
            warn "$pkg: enables and starts the system service $unit at install (it also runs in Plasma; check what it does, e.g. whether it listens on the network)"
        done < <(grep -v -- '--user' <<< "$post" | grep -oE "deb-systemd-helper (--quiet )?enable '?[^' ]+\.(service|socket|timer)" | awk '{print $NF}' | tr -d "'" | sort -u)
        while read -r unit; do
            n_svc=$((n_svc + 1)); GUARD_USER_UNITS+=("$unit")
            warn "$pkg: enables the user service $unit for every graphical session, Plasma's too (plasma-guard.sh limits it to Hyprland)"
        done < <(grep -- '--user' <<< "$post" | grep -oE "enable '?[^' ]+\.(service|socket|timer)" | awk '{print $NF}' | tr -d "'" | sort -u)
        while read -r alt; do
            case "$alt" in
                x-session-manager|x-window-manager|x-terminal-emulator|x-www-browser|x-cursor-theme)
                    warn "$pkg: registers the alternative $alt (auto mode picks the highest priority; check: update-alternatives --display $alt)" ;;
                *) log "      note: $pkg registers the alternative $alt" ;;
            esac
        done < <(grep -oE 'update-alternatives +--install +[^ ]+ +[^ ]+' <<< "$post" | awk '{print $4}' | sort -u)
        grep -q 'setcap' <<< "$post" && log "      note: $pkg sets file capabilities (setcap) in its postinst"
        grep -qE '^\./(usr/share/polkit-1/rules\.d|etc/polkit-1)' "$d/list" && log "      note: $pkg adds polkit rules"
        grep -qE '^\./(usr/)?lib/udev/rules\.d/' "$d/list" && log "      note: $pkg adds udev rules"
    done
    log "      looked inside $(ls "$d"/*.deb 2>/dev/null | wc -l) package(s): $n_auto autostart or session-wide file(s), $n_svc enabled service(s)"
    [ "$n_auto" = 0 ] && [ "$n_svc" = 0 ] && pass "$2: nothing in these packages starts on its own in Plasma"
    return 0
}

self_test() {
    local t; t=$(mktemp -d); LOG=/dev/null
    cat > "$t/ok" <<'S'
NOTE: This is only a simulation!
Inst libaquamarine8 (0.9.5-1~bpo13+1 Debian Backports:stable-backports [amd64])
Inst hyprland [0.41.2+ds-1.3] (0.55.2+ds-1~bpo13+1 Debian Backports:stable-backports [amd64])
Conf libaquamarine8 (0.9.5-1~bpo13+1 Debian Backports:stable-backports [amd64])
S
    cat > "$t/bad" <<'S'
Inst libinput10 [1.28.1-1] (1.29.0-1~bpo13+1 Debian Backports:stable-backports [amd64])
Remv kwin-wayland [4:6.3.6-1]
Inst hyprland (0.55.2+ds-1~bpo13+1 Debian Backports:stable-backports [amd64])
S
    cat > "$t/stale" <<'S'
Inst libdrm2 [2.4.124-2] (2.4.124-2+deb13u1 Debian:13.6/stable [amd64])
Inst hyprland (0.55.2+ds-1~bpo13+1 Debian Backports:stable-backports [amd64])
S
    printf 'E: Unable to correct problems, you have held broken packages.\n' > "$t/err"
    local ok=1
    expect() { # FILE PASS WARN FAIL
        PASS=0 WARN=0 FAIL=0; judge "$t/$1" "$1" > /dev/null
        if [ "$PASS/$WARN/$FAIL" = "$2/$3/$4" ]; then echo "ok   $1 → $PASS/$WARN/$FAIL"
        else echo "FAIL $1: wanted $2/$3/$4, got $PASS/$WARN/$FAIL"; ok=0; fi
    }
    expect ok 1 0 0; expect bad 0 0 2; expect stale 0 1 0; expect err 0 0 1
    auto() { # CONTENT WANT_WARN
        printf '[Desktop Entry]\n%s\n' "$1" > "$t/a.desktop"
        WARN=0; judge_autostart "$t/a.desktop" pkg a.desktop > /dev/null
        if [ "$WARN" = "$2" ]; then echo "ok   autostart '$1' → warn=$WARN"
        else echo "FAIL autostart '$1': wanted warn=$2, got $WARN"; ok=0; fi
    }
    auto "Exec=blueman-applet" 1; auto "OnlyShowIn=Hyprland;" 0; auto "NotShowIn=KDE;GNOME;" 0
    auto "OnlyShowIn=KDE;XFCE;" 1; auto "Hidden=true" 0
    sf() { local got; got=$(session_file "$1")
        if [ "$got" = "$2" ]; then echo "ok   session_file $1 → ${got:-none}"; else echo "FAIL session_file $1: wanted ${2:-none}, got ${got:-none}"; ok=0; fi; }
    sf ./etc/profile.d/x.sh warn; sf ./etc/xdg/Thunar/uca.xml note; sf ./etc/xdg/xfce4/xfconf/ ""
    sf ./etc/xdg/menus/xfce-applications.menu note; sf ./etc/xdg/menus/applications.menu warn
    sf ./etc/xdg/mimeapps.list warn; sf ./etc/xdg/gtk-3.0/settings.ini warn; sf ./usr/bin/x ""
    [ "$(parse_sim "$t/ok" | head -n 1)" = "$(printf 'install\tlibaquamarine8\t-\t0.9.5-1~bpo13+1\tDebian Backports:stable-backports')" ] \
        && echo "ok   parse: new package, version and release" || { echo "FAIL parse"; ok=0; }
    rm -rf "$t"
    [ "$ok" = 1 ] && { echo "SELF-TEST PASS"; exit 0; } || { echo "SELF-TEST FAILED"; exit 1; }
}
[ "$SELF_TEST" = 1 ] && self_test

#= ---- setup ----------------------------------------------------------------
mkdir -p "$OUT"
STAMP=$(date +%Y%m%d-%H%M%S)
LOG="$OUT/preflight-$STAMP.log"
: > "$LOG"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/gliff-preflight.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
log "gliff Debian preflight 1.4.0 — $(date -Is) — read-only; output in $OUT"

#= ---- 1. the system ----------------------------------------------------------
section "1. System"
# shellcheck disable=SC1091
. /etc/os-release
CODENAME=${VERSION_CODENAME:-}
DEBIAN_VER=$(cat /etc/debian_version 2>/dev/null || echo "?")
log "      $PRETTY_NAME (ID=$ID, codename ${CODENAME:-?}, debian_version $DEBIAN_VER)"
#= A released Debian 13 says "13.x" (testing says "trixie/sid", and so does
#= Ubuntu 24.04: neither counts); ParrotOS 7 is Debian 13 based.
if { [ "$ID" = debian ] && [[ "$DEBIAN_VER" =~ ^13\. ]]; } ||
   { [ "$ID" = parrot ] && [[ "${VERSION_ID:-}" == 7* ]]; } ||
   { [[ " ${ID_LIKE:-} " == *" debian "* ]] && [[ "$DEBIAN_VER" =~ ^13\. ]]; }; then
    pass "Debian 13 (trixie) base"
else
    fail "not a Debian 13 base: trixie-backports and these package names assume it"
fi
command -v apt-get > /dev/null || { fail "apt-get not found"; exit 1; }

#= ---- 2. apt, isolated, with trixie-backports ------------------------------
section "2. Package sources (isolated copy; /etc/apt is only read)"
mkdir -p "$WORK/lists/partial" "$WORK/cache/archives/partial" "$WORK/sources.list.d" "$WORK/preferences.d"
cp /etc/apt/sources.list "$WORK/sources.list" 2>/dev/null || : > "$WORK/sources.list"
cp /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources "$WORK/sources.list.d/" 2>/dev/null || true
cp /etc/apt/preferences.d/* "$WORK/preferences.d/" 2>/dev/null || true
cp /etc/apt/preferences "$WORK/preferences" 2>/dev/null || : > "$WORK/preferences"
if grep -rqsE 'trixie-backports' "$WORK/sources.list" "$WORK/sources.list.d"; then
    log "      trixie-backports is already in your sources"
    BP_SRC=""
else
    if [ -r "$BACKPORTS_LINE_KEY" ]; then
        BP_SRC="deb [signed-by=$BACKPORTS_LINE_KEY] http://deb.debian.org/debian trixie-backports main"
    else
        warn "the Debian archive key ($BACKPORTS_LINE_KEY) is missing: 'sudo apt install debian-archive-keyring' (from your current sources) makes backports verifiable"
        BP_SRC="deb http://deb.debian.org/debian trixie-backports main"
    fi
    printf '%s\n' "$BP_SRC" > "$WORK/sources.list.d/gliff-trixie-backports.list"
    printf '%s\n' "$BP_SRC" > "$OUT/trixie-backports.list"
    log "      simulating with: $BP_SRC"
fi
#= The pin: everything from backports is refused (-1) except the Hyprland
#= family (500), so apt can never reach for another backported library.
{
    printf 'Package: %s\nPin: release n=trixie-backports\nPin-Priority: 500\n\n' "$ALLOW_GLOBS"
    printf 'Package: *\nPin: release n=trixie-backports\nPin-Priority: -1\n'
} > "$OUT/hyprland-backports.pref"
cp "$OUT/hyprland-backports.pref" "$WORK/preferences.d/zz-gliff-hyprland-backports.pref"

APT=(apt-get -o Dir::Etc::SourceList="$WORK/sources.list" -o Dir::Etc::SourceParts="$WORK/sources.list.d"
     -o Dir::Etc::Preferences="$WORK/preferences" -o Dir::Etc::PreferencesParts="$WORK/preferences.d"
     -o Dir::State::Lists="$WORK/lists" -o Dir::Cache="$WORK/cache" -o Debug::NoLocking=1
     -o APT::Sandbox::User="$(id -un)" -o Acquire::Languages=none)
if "${APT[@]}" -q update > "$OUT/apt-update-$STAMP.txt" 2>&1; then
    if grep -qE '^(W|E): .*trixie-backports' "$OUT/apt-update-$STAMP.txt"; then
        warn "trixie-backports could not be read or verified (only matters if the plan needs it): $(grep -E '^(W|E): .*trixie-backports' "$OUT/apt-update-$STAMP.txt" | head -n 2 | tr '\n' ' ')"
    else
        pass "package lists read (yours plus trixie-backports), into a temporary folder"
    fi
else
    UPDATE_ERR=1
    warn "some sources failed to update (see $OUT/apt-update-$STAMP.txt); they give apt no packages, so they are not in the plan, but fix or disable them:"
    { grep -E '^(E|W|Err):' "$OUT/apt-update-$STAMP.txt" || tail -n 5 "$OUT/apt-update-$STAMP.txt"; } | head -n 8 | while read -r l; do log "        $l"; done
fi
INST_OPTS=(--no-install-recommends)
[ "$RECOMMENDS" = 1 ] && INST_OPTS=()
HYPR_INSTALLED=$(dpkg-query -W -f='${db:Status-Abbrev} ${Version}' hyprland 2>/dev/null | awk '$1 ~ /^ii/ {print $2}')
if [ -n "$HYPR_INSTALLED" ]; then
    BP_VER=$HYPR_INSTALLED; log "      hyprland already installed: $BP_VER"
else
    BP_VER=$({ "${APT[@]}" -q -s install hyprland 2>/dev/null || true; } | awk '/^Inst hyprland /{print}' | sed -E 's/.*\(([^ ]+).*/\1/')
    log "      hyprland that would be installed: ${BP_VER:-none}"
fi
if [ -n "$BP_VER" ] && dpkg --compare-versions "${BP_VER%%+*}" ge 0.54; then
    pass "Hyprland $BP_VER ≥ 0.54 (ext-image-copy-capture, which gliff-server captures with)"
else
    fail "no Hyprland ≥ 0.54 available with the pin (found: ${BP_VER:-none})"
fi

#= ---- 3. the Hyprland install --------------------------------------------------
section "3. Installing Hyprland (pinned: only the Hyprland family from backports)"
"${APT[@]}" -s install "${INST_OPTS[@]}" $SERVER_PKGS > "$OUT/sim-hyprland-$STAMP.txt" 2>&1 || true
HYPR_REL=$(parse_sim "$OUT/sim-hyprland-$STAMP.txt" | awk -F'\t' '$2 == "hyprland" {print $5}')
log "      hyprland comes from: ${HYPR_REL:-?}"
if [ "$RECOMMENDS" = 0 ]; then
    # shellcheck disable=SC2086
    "${APT[@]}" -s install $SERVER_PKGS > "$OUT/sim-hyprland-recommends-$STAMP.txt" 2>&1 || true
    WITH_REC=$(parse_sim "$OUT/sim-hyprland-recommends-$STAMP.txt" | awk -F'\t' '$1 == "install"' | wc -l)
    log "      without Recommends; with them apt would add $WITH_REC package(s) (see sim-hyprland-recommends-$STAMP.txt; --with-recommends to keep them)"
fi
judge "$OUT/sim-hyprland-$STAMP.txt" "hyprland"
NEW_SERVER=$(parse_sim "$OUT/sim-hyprland-$STAMP.txt" | awk -F'\t' '$1=="install"{print $2}' | tr '\n' ' ')

#= ---- 4. build dependencies (Debian main) ----------------------------------------
section "4. gliff's build dependencies"
# shellcheck disable=SC2086
"${APT[@]}" -s install "${INST_OPTS[@]}" $BUILD_PKGS > "$OUT/sim-build-$STAMP.txt" 2>&1 || true
judge "$OUT/sim-build-$STAMP.txt" "build dependencies"
NEW_BUILD=$(parse_sim "$OUT/sim-build-$STAMP.txt" | awk -F'\t' '$1=="install"{print $2}' | tr '\n' ' ')
if [ -n "$EXTRA" ]; then
    # shellcheck disable=SC2086
    "${APT[@]}" -s install "${INST_OPTS[@]}" $EXTRA > "$OUT/sim-extra-$STAMP.txt" 2>&1 || true
    judge "$OUT/sim-extra-$STAMP.txt" "extra ($EXTRA)"
fi
#= All together, as one install would see them.
# shellcheck disable=SC2086
"${APT[@]}" -s install "${INST_OPTS[@]}" $SERVER_PKGS $BUILD_PKGS $EXTRA > "$OUT/sim-all-$STAMP.txt" 2>&1 || true
judge "$OUT/sim-all-$STAMP.txt" "everything together"
NEW_ALL=$(parse_sim "$OUT/sim-all-$STAMP.txt" | awk -F'\t' '$1=="install"{print $2}' | tr '\n' ' ')
#= Backports is only needed when the plan takes something from it.
NEED_BP=1
if grep -q '^E: ' "$OUT/sim-all-$STAMP.txt"; then
    log "      (apt could not resolve the plan: backports kept in install.sh, nothing to look inside)"; SCAN=0
elif parse_sim "$OUT/sim-all-$STAMP.txt" | awk -F'\t' '$5 ~ /backports/ {f=1} END {exit !f}'; then
    NEED_BP=1; log "      the plan takes packages from trixie-backports: install.sh adds it, with the pin"
else
    NEED_BP=0; pass "nothing comes from trixie-backports: your own sources have it all, so install.sh adds no source and no pin"
fi
if [ "$SCAN" = 1 ]; then
    section "4b. Inside the planned packages (what starts on its own)"
    scan_debs "$OUT/sim-all-$STAMP.txt" "plan"
fi

#= ---- 5. the desktop --------------------------------------------------------
section "5. Desktop"
DM=$(basename "$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || echo none)" .service)
log "      display manager: $DM; this session: ${XDG_CURRENT_DESKTOP:-?} on ${XDG_SESSION_TYPE:-?}"
{ ls /usr/share/wayland-sessions/ 2>/dev/null || true; } | sed 's/^/      session: /' | tee -a "$LOG"
if [ -e /usr/share/wayland-sessions/hyprland.desktop ] && [ -n "$HYPR_INSTALLED" ]; then
    pass "Hyprland's session entry is installed (from the hyprland package); Plasma stays the default at the login screen"
elif [ -e /usr/share/wayland-sessions/hyprland.desktop ]; then
    warn "a Hyprland session is already installed (which version? 'hyprctl version' from it)"
else
    pass "Hyprland will be a separate entry at the login screen; $DM keeps your last session (Plasma) as the default"
fi
if dpkg-query -W -f='${Status}' xdg-desktop-portal-kde 2>/dev/null | grep -q 'ok installed'; then
    pass "Plasma's portal (xdg-desktop-portal-kde) stays in use in Plasma: the Hyprland portal is only used where XDG_CURRENT_DESKTOP=Hyprland"
else
    log "      xdg-desktop-portal-kde not installed (not a Plasma desktop?)"
fi

#= ---- 6. GPU -------------------------------------------------------------------
section "6. GPU (what gliff uses; without it, gliff falls back to the CPU)"
if ls /dev/dri/renderD* > /dev/null 2>&1; then
    pass "render node: $(ls /dev/dri/renderD* | tr '\n' ' ')"
    id -nG | grep -qwE 'render|video' || warn "you are not in the render or video group (some drivers need it)"
else
    warn "no /dev/dri/renderD*: no GPU decode or encode"
fi
if command -v vainfo > /dev/null; then
    NODE=$(ls /dev/dri/renderD* 2>/dev/null | head -n 1)
    #= On the render node, as gliff opens it (libva-drm), whatever the session.
    VA=$(vainfo --display drm --device "${NODE:-/dev/dri/renderD128}" 2>&1 || true)
    printf '%s\n' "$VA" > "$OUT/vainfo-$STAMP.txt"
    if grep -qE 'VAProfileH264(Main|High).*VAEntrypointVLD' <<< "$VA"; then pass "VA-API H.264 decode (client)"; else warn "no VA-API H.264 decode: the client decodes on the CPU"; fi
    if grep -qE 'VAProfileH264(Main|High).*VAEntrypointEncSlice' <<< "$VA"; then pass "VA-API H.264 encode (server)"; else warn "no VA-API H.264 encode: the server encodes on the CPU"; fi
    grep -qE 'VAProfileH264' <<< "$VA" || log "      vainfo said: $(grep -m2 -iE 'error|fail|driver' <<< "$VA" | tr '\n' ' ')"
else
    log "      vainfo not installed (it is in the build dependencies); re-run after"
fi
if command -v vulkaninfo > /dev/null; then
    if vulkaninfo --summary > "$OUT/vulkan-$STAMP.txt" 2>&1; then pass "Vulkan: $(grep -m1 deviceName "$OUT/vulkan-$STAMP.txt" | sed 's/.*= //')"; else warn "vulkaninfo failed: no Vulkan compute, CPU colour conversion"; fi
else
    log "      vulkaninfo not installed (it is in the build dependencies)"
fi

#= ---- 7. disk -------------------------------------------------------------------
section "7. Disk"
FREE_KB=$(df -Pk "$HOME" | awk 'NR==2{print $4}')
if [ "$FREE_KB" -ge $((8 * 1024 * 1024)) ]; then pass "$((FREE_KB / 1024 / 1024)) GiB free in $HOME (Rust toolchain + build need ~6 GiB)"
else warn "only $((FREE_KB / 1024 / 1024)) GiB free in $HOME; the Rust toolchain and build need ~6 GiB"; fi

#= ---- 8. rollback ----------------------------------------------------------------
section "8. Rollback"
dpkg --get-selections > "$OUT/selections-before-$STAMP.txt"
apt-mark showmanual > "$OUT/manual-before-$STAMP.txt"
log "      saved the package list as it is now: $OUT/selections-before-$STAMP.txt"
ROOTFS=$(findmnt -no FSTYPE / 2>/dev/null || echo "?")
if command -v timeshift > /dev/null || command -v snapper > /dev/null; then
    pass "snapshot tool present ($(command -v timeshift snapper | xargs -n1 basename | tr '\n' ' ')) on $ROOTFS: take a snapshot right before installing"
else
    warn "no Timeshift or Snapper (root is $ROOTFS): rollback is by removing the new packages (below), not a snapshot"
fi

#= ---- the commands --------------------------------------------------------------
{
    echo "#!/bin/sh"
    echo "#= Generated by debian-preflight.sh $STAMP. Review before running."
    echo "set -eu"
    if [ "$NEED_BP" = 1 ]; then
        [ -n "${BP_SRC:-}" ] && echo "sudo install -m644 '$OUT/trixie-backports.list' /etc/apt/sources.list.d/trixie-backports.list"
        echo "sudo install -m644 '$OUT/hyprland-backports.pref' /etc/apt/preferences.d/gliff-hyprland-backports.pref"
    fi
    if [ "$UPDATE_ERR" = 1 ]; then
        echo "#= Some sources failed to update in the preflight: carry on past them; the plan check below still guards."
        echo "sudo apt update || echo 'apt update reported errors (above); continuing to the plan check'"
    else
        echo "sudo apt update"
    fi
    echo "apt-get -s install ${INST_OPTS[*]} $SERVER_PKGS $BUILD_PKGS $EXTRA | grep -E '^(Inst|Remv)' > '$OUT/sim-final.txt'"
    echo "cmp -s '$OUT/sim-final.txt' '$OUT/sim-expected.txt' || { echo 'apt would now do something else than the preflight saw: stopping'; diff '$OUT/sim-expected.txt' '$OUT/sim-final.txt'; exit 1; }"
    echo "sudo apt install ${INST_OPTS[*]} $SERVER_PKGS $BUILD_PKGS $EXTRA"
} > "$OUT/install.sh"
grep -E '^(Inst|Remv)' "$OUT/sim-all-$STAMP.txt" > "$OUT/sim-expected.txt" || true
{
    echo "#!/bin/sh"
    echo "#= Undo: remove what the install added, then the pin and the source."
    echo "set -eu"
    echo "sudo apt purge $NEW_ALL"
    [ "$NEED_BP" = 1 ] && echo "sudo rm -f /etc/apt/preferences.d/gliff-hyprland-backports.pref /etc/apt/sources.list.d/trixie-backports.list"
    echo "sudo apt update"
    echo "#= Compare with the saved list: dpkg --get-selections | diff '$OUT/selections-before-$STAMP.txt' -"
} > "$OUT/rollback.sh"
chmod +x "$OUT/install.sh" "$OUT/rollback.sh"

#= ---- plasma-guard.sh: keep what the scan flagged out of Plasma -------------
{
    echo "#!/bin/sh"
    echo "#= Generated by debian-preflight.sh $STAMP. Run it AFTER install.sh, as you."
    echo "#= Keeps autostart entries and user services the preflight flagged out of Plasma:"
    echo "#=   autostart: a copy in ~/.config/autostart with KDE added to NotShowIn (only yours);"
    echo "#=   user services: a drop-in ConditionEnvironment=XDG_CURRENT_DESKTOP=Hyprland (sudo, all users)."
    echo "#= --undo removes exactly what it added. Hyprland never reads autostart entries."
    echo "set -eu"
    echo "MARK='# added by gliff plasma-guard'"
    echo "DROPIN=gliff-only-hyprland.conf"
    echo 'UNDO=0; [ "${1:-}" = --undo ] && UNDO=1'
    echo 'A="${XDG_CONFIG_HOME:-$HOME/.config}/autostart"; mkdir -p "$A"'
    for e in "${GUARD_AUTOSTART[@]}"; do
        echo "f=/etc/xdg/autostart/$e; o=\"\$A/$e\""
        echo 'if [ "$UNDO" = 1 ]; then grep -qF "$MARK" "$o" 2>/dev/null && rm -f "$o" && echo "removed $o"; :'
        echo 'elif [ -e "$o" ]; then echo "kept your own $o"'
        echo 'elif [ -e "$f" ]; then'
        echo '    n=$(sed -n "s/^NotShowIn=//p" "$f" | head -n 1)'
        echo '    awk -v n="NotShowIn=${n}KDE;" -v m="$MARK" '"'"'/^NotShowIn=/ {next} {print} /^\[Desktop Entry\]/ {print m; print n}'"'"' "$f" > "$o" && echo "$o: not in Plasma"'
        echo 'else echo "$f not installed; skipped"; fi'
    done
    for u in "${GUARD_USER_UNITS[@]}"; do
        echo "d=/etc/systemd/user/$u.d"
        echo 'if [ "$UNDO" = 1 ]; then sudo rm -f "$d/$DROPIN"; sudo rmdir "$d" 2>/dev/null || true; echo "'"$u"': drop-in removed"'
        echo 'else sudo mkdir -p "$d" && printf "[Unit]\n%s\nConditionEnvironment=XDG_CURRENT_DESKTOP=Hyprland\n" "$MARK" | sudo tee "$d/$DROPIN" > /dev/null && echo "'"$u"': only in Hyprland"; fi'
    done
    for u in "${GUARD_SYS_UNITS[@]}"; do
        echo "#= System service $u runs for every session; to turn it off: sudo systemctl disable --now $u"
    done
    echo 'systemctl --user daemon-reload 2>/dev/null || true'
    echo 'echo "done; log out of Plasma and back in to check"'
} > "$OUT/plasma-guard.sh"
chmod +x "$OUT/plasma-guard.sh"
[ $(( ${#GUARD_AUTOSTART[@]} + ${#GUARD_USER_UNITS[@]} )) -gt 0 ] &&
    log "      after installing, run $OUT/plasma-guard.sh: keeps ${#GUARD_AUTOSTART[@]} autostart entr(y/ies) and ${#GUARD_USER_UNITS[@]} user service(s) out of Plasma"

section "Summary"
log "      PASS $PASS, WARN $WARN, FAIL $FAIL"
log "      would add: $NEW_ALL"
log "      review: $OUT/install.sh (stops if apt's plan changed) and $OUT/rollback.sh"
if [ "$FAIL" -gt 0 ]; then log "      RESULT: do not install — send the log: $LOG"; exit 1; fi
if [ "$WARN" -gt 0 ]; then log "      RESULT: safe as far as apt can tell; read the warnings"; exit 2; fi
log "      RESULT: safe as far as apt can tell"
