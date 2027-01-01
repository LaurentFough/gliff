#!/usr/bin/env bash
#= ==========================================================================
#= debian-preflight.sh — read-only checks before installing Hyprland (from
#= trixie-backports) and gliff's build dependencies on a Debian 13 desktop
#= you depend on, such as ParrotOS 7 with KDE Plasma.
#= Version: 1.0.0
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
#= Usage: scripts/debian-preflight.sh [-o OUT] [-x "PKG …"] [--self-test] [-h]
#=   -o OUT         output folder (default ~/gliff-preflight)
#=   -x "PKG …"     also simulate these (e.g. "distrobox podman")
#=   --self-test    test the simulation parser on built-in samples, then exit
#= Exit: 0 all PASS, 2 warnings only, 1 a FAIL (do not install).
#= Logging: stdout and OUT/preflight-<time>.log.
#= Refs: apt-get(8) -s, apt_preferences(5), https://backports.debian.org/Instructions/
#= ==========================================================================
set -euo pipefail

OUT="$HOME/gliff-preflight"
EXTRA=""
SELF_TEST=0
#= The packages the pin lets come from backports: Hyprland and its own
#= libraries (aquamarine, hyprutils, hyprlang, hyprcursor, hyprgraphics…).
ALLOW_GLOBS="hypr* libhypr* aquamarine* libaquamarine* xdg-desktop-portal-hyprland hyprwayland-scanner"
SERVER_PKGS="hyprland xdg-desktop-portal-hyprland"
#= gliff's build dependencies on Debian (PKGBUILD depends/makedepends).
BUILD_PKGS="build-essential pkg-config cmake nasm git curl python3 libgtk-4-dev libadwaita-1-dev libva-dev libdrm-dev libgbm-dev libvulkan-dev libwayland-dev libxkbcommon-dev libasound2-dev libdbus-1-dev openssh-client avahi-daemon mesa-vulkan-drivers mesa-va-drivers vainfo vulkan-tools"
BACKPORTS_LINE_KEY=/usr/share/keyrings/debian-archive-keyring.gpg

PASS=0 WARN=0 FAIL=0
LOG=/dev/null

usage() { sed -n 's/^#= \{0,1\}//p' "$0" | sed -n '/^Usage:/,/^Logging:/p'; }

while [ $# -gt 0 ]; do
    case "$1" in
        -o) OUT=${2:?-o needs a folder}; shift 2 ;;
        -x) EXTRA=${2:?-x needs package names}; shift 2 ;;
        --self-test) SELF_TEST=1; shift ;;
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
log "gliff Debian preflight 1.0.0 — $(date -Is) — read-only; output in $OUT"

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
        fail "trixie-backports could not be read or verified: $(grep -E '^(W|E): .*trixie-backports' "$OUT/apt-update-$STAMP.txt" | head -n 2 | tr '\n' ' ')"
    else
        pass "package lists read (yours plus trixie-backports), into a temporary folder"
    fi
else
    fail "apt-get update (isolated) failed: see $OUT/apt-update-$STAMP.txt"
fi
BP_VER=$({ "${APT[@]}" -q -s install hyprland 2>/dev/null || true; } | awk '/^Inst hyprland /{print}' | sed -E 's/.*\(([^ ]+).*/\1/')
log "      hyprland that would be installed: ${BP_VER:-none}"
if [ -n "$BP_VER" ] && dpkg --compare-versions "${BP_VER%%+*}" ge 0.54; then
    pass "Hyprland $BP_VER ≥ 0.54 (ext-image-copy-capture, which gliff-server captures with)"
else
    fail "no Hyprland ≥ 0.54 available with the pin (found: ${BP_VER:-none})"
fi

#= ---- 3. the Hyprland install --------------------------------------------------
section "3. Installing Hyprland (pinned: only the Hyprland family from backports)"
"${APT[@]}" -s install $SERVER_PKGS > "$OUT/sim-hyprland-$STAMP.txt" 2>&1 || true
judge "$OUT/sim-hyprland-$STAMP.txt" "hyprland"
NEW_SERVER=$(parse_sim "$OUT/sim-hyprland-$STAMP.txt" | awk -F'\t' '$1=="install"{print $2}' | tr '\n' ' ')

#= ---- 4. build dependencies (Debian main) ----------------------------------------
section "4. gliff's build dependencies"
# shellcheck disable=SC2086
"${APT[@]}" -s install $BUILD_PKGS > "$OUT/sim-build-$STAMP.txt" 2>&1 || true
judge "$OUT/sim-build-$STAMP.txt" "build dependencies"
NEW_BUILD=$(parse_sim "$OUT/sim-build-$STAMP.txt" | awk -F'\t' '$1=="install"{print $2}' | tr '\n' ' ')
if [ -n "$EXTRA" ]; then
    # shellcheck disable=SC2086
    "${APT[@]}" -s install $EXTRA > "$OUT/sim-extra-$STAMP.txt" 2>&1 || true
    judge "$OUT/sim-extra-$STAMP.txt" "extra ($EXTRA)"
fi
#= All together, as one install would see them.
# shellcheck disable=SC2086
"${APT[@]}" -s install $SERVER_PKGS $BUILD_PKGS $EXTRA > "$OUT/sim-all-$STAMP.txt" 2>&1 || true
judge "$OUT/sim-all-$STAMP.txt" "everything together"

#= ---- 5. the desktop --------------------------------------------------------
section "5. Desktop"
DM=$(basename "$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || echo none)" .service)
log "      display manager: $DM; this session: ${XDG_CURRENT_DESKTOP:-?} on ${XDG_SESSION_TYPE:-?}"
{ ls /usr/share/wayland-sessions/ 2>/dev/null || true; } | sed 's/^/      session: /' | tee -a "$LOG"
if [ -e /usr/share/wayland-sessions/hyprland.desktop ]; then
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
    VA=$(vainfo 2>/dev/null || true)
    printf '%s\n' "$VA" > "$OUT/vainfo-$STAMP.txt"
    if grep -qE 'VAProfileH264(Main|High).*VAEntrypointVLD' <<< "$VA"; then pass "VA-API H.264 decode (client)"; else warn "no VA-API H.264 decode: the client decodes on the CPU"; fi
    if grep -qE 'VAProfileH264(Main|High).*VAEntrypointEncSlice' <<< "$VA"; then pass "VA-API H.264 encode (server)"; else warn "no VA-API H.264 encode: the server encodes on the CPU"; fi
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
    [ -n "${BP_SRC:-}" ] && echo "sudo install -m644 '$OUT/trixie-backports.list' /etc/apt/sources.list.d/trixie-backports.list"
    echo "sudo install -m644 '$OUT/hyprland-backports.pref' /etc/apt/preferences.d/gliff-hyprland-backports.pref"
    echo "sudo apt update"
    echo "apt-get -s install $SERVER_PKGS $BUILD_PKGS $EXTRA | grep -E '^(Inst|Remv)' > '$OUT/sim-final.txt'"
    echo "cmp -s '$OUT/sim-final.txt' '$OUT/sim-expected.txt' || { echo 'apt would now do something else than the preflight saw: stopping'; diff '$OUT/sim-expected.txt' '$OUT/sim-final.txt'; exit 1; }"
    echo "sudo apt install $SERVER_PKGS $BUILD_PKGS $EXTRA"
} > "$OUT/install.sh"
grep -E '^(Inst|Remv)' "$OUT/sim-all-$STAMP.txt" > "$OUT/sim-expected.txt" || true
{
    echo "#!/bin/sh"
    echo "#= Undo: remove what the install added, then the pin and the source."
    echo "set -eu"
    echo "sudo apt purge $NEW_SERVER $NEW_BUILD"
    echo "sudo rm -f /etc/apt/preferences.d/gliff-hyprland-backports.pref /etc/apt/sources.list.d/trixie-backports.list"
    echo "sudo apt update"
    echo "#= Compare with the saved list: dpkg --get-selections | diff '$OUT/selections-before-$STAMP.txt' -"
} > "$OUT/rollback.sh"
chmod +x "$OUT/install.sh" "$OUT/rollback.sh"

section "Summary"
log "      PASS $PASS, WARN $WARN, FAIL $FAIL"
log "      would add: ${NEW_SERVER}${NEW_BUILD}"
log "      review: $OUT/install.sh (stops if apt's plan changed) and $OUT/rollback.sh"
if [ "$FAIL" -gt 0 ]; then log "      RESULT: do not install — send the log: $LOG"; exit 1; fi
if [ "$WARN" -gt 0 ]; then log "      RESULT: safe as far as apt can tell; read the warnings"; exit 2; fi
log "      RESULT: safe as far as apt can tell"
