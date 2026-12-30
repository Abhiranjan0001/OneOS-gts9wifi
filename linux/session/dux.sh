#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# OneOS Linux: Dux Modular Shell (dux-shell, Quickshell + Go) on the niri compositor, direct DRM/KMS only
# (DISPLAY_BACKEND=drm). Sourced by linux/common/session-inner.sh after linux/session/common.sh.
#
# niri opens the GPU and the evdev nodes through libseat (seatd here) and finds them through libudev, so the
# udev database comes from drm-seat.sh, as for GNOME. oneos-hwd --system still serves login1, which Dux uses
# for the session lock and the backlight.
# shellcheck disable=SC2154

echo "x400: desktop environment = Dux Shell (niri, direct DRM/KMS on ${DISPLAY_DRM_DEV:-/dev/dri/card0})" >> /tmp/gpu-choice.txt
if [ "${DISPLAY_BACKEND:-wlhost}" != drm ]; then
  echo "oneos-linux: Dux Shell (niri) needs DISPLAY_BACKEND=drm (this device profile uses ${DISPLAY_BACKEND:-wlhost})" >&2
  exit 1
fi
for _b in niri dms; do
  command -v "$_b" >/dev/null 2>&1 || { echo "oneos-linux: $_b is not installed in this image (pacman -S niri dux-shell)" >&2; exit 1; }
done

grp radio

DRM_OUT=${DISPLAY_DRM_OUTPUT:-DSI-1}
DRM_DEV=${DISPLAY_DRM_DEV:-/dev/dri/card0}
grant_guest_dev "$DRM_DEV"

# udev database, udevd, Vulkan ICD and switcheroo-control (shared with gnome.sh)
. "$SESSION_DIR/drm-seat.sh"

# seatd: niri takes the DRM and input devices through libseat
rm -f /run/seatd.sock
SEATD_PID=""
if [ -x /usr/bin/seatd ]; then
  SEATD_VTBOUND=0 /usr/bin/seatd -u root -g video -l info > /tmp/seatd.log 2>&1 &
  SEATD_PID=$!
  n=0; while [ $n -lt 30 ] && [ ! -S /run/seatd.sock ]; do sleep 0.1; n=$((n + 1)); done
  grant_guest_dev /run/seatd.sock
  export LIBSEAT_BACKEND=seatd SEATD_SOCK=/run/seatd.sock
fi

# login1 from oneos-hwd (Dux: lock, idle inhibit, backlight)
if [ -x /tmp/x400/sensors/oneos-hwd ] && [ -S /run/dbus/system_bus_socket ] && ! pgrep -f 'oneos-hwd --system' >/dev/null 2>&1; then
  n=0; while [ $n -lt 20 ] && [ ! -S /run/x400-hw/hw.sock ]; do sleep 0.1; n=$((n + 1)); done
  if [ -S /run/x400-hw/hw.sock ]; then
    /tmp/x400/sensors/oneos-hwd --system --socket /run/x400-hw/hw.sock </dev/null > /tmp/oneos-hwd-sys.log 2>&1 &
    sleep 0.3
  fi
fi

# sd-login state for session c1 (what systemd-logind would write)
mkdir -p /run/systemd/sessions /run/systemd/users /run/systemd/seats
printf 'UID=%s\nUSER=%s\nACTIVE=1\nIS_DISPLAY=1\nSTATE=active\nREMOTE=0\nTYPE=wayland\nORIGINAL_TYPE=wayland\nCLASS=user\nSEAT=seat0\nVTNR=1\nSERVICE=oneos\nDESKTOP=niri\n' \
  "$UIDN" "$U" > /run/systemd/sessions/c1
printf 'NAME=%s\nSTATE=active\nRUNTIME=%s\nDISPLAY=c1\nSESSIONS=c1\nSEATS=seat0\nACTIVE_SESSIONS=c1\nACTIVE_SEATS=seat0\nONLINE_SESSIONS=c1\nONLINE_SEATS=seat0\n' \
  "$U" "$XDG_RUNTIME_DIR" > "/run/systemd/users/$UIDN"
printf 'IS_SEAT0=1\nCAN_MULTI_SESSION=1\nCAN_TTY=0\nCAN_GRAPHICAL=1\nACTIVE=c1\nACTIVE_UID=%s\nSESSIONS=c1\nUIDS=%s\n' \
  "$UIDN" "$UIDN" > /run/systemd/seats/seat0
export XDG_SESSION_ID=c1 XDG_SEAT=seat0 XDG_VTNR=1 XDG_SESSION_CLASS=user

# Backlight: lift a near-zero level left by One UI at night (as gnome.sh)
for _bl in /sys/class/backlight/*; do
  [ -f "$_bl/max_brightness" ] && [ -w "$_bl/brightness" ] || continue
  _max=$(cat "$_bl/max_brightness" 2>/dev/null); _cur=$(cat "$_bl/brightness" 2>/dev/null)
  case "$_max$_cur" in ''|*[!0-9]*) continue ;; esac
  [ "$_cur" -lt $((_max / 8)) ] && echo $((_max / 3)) > "$_bl/brightness" 2>/dev/null || true
done

# On-screen keyboard (input-method-v2: it shows itself when a text field takes focus; the bottom-edge swipe
# toggles it through sm.puri.OSK0). ONEOS_DUX_OSK picks it:
# - squeekboard (default).
# - stevia: Phosh's newer keyboard (word prediction, long-press accents, emoji, a terminal layout with
#   Ctrl/Alt/Esc/arrows). Arch's build gives up outside Phosh (it insists on phoc's zphoc_device_state_v1:
#   "Failed to find all Wayland globals"); linux/stevia/stevia-non-phoc.patch makes that optional, and the
#   stage installs the patched binary as /usr/local/bin/phosh-osk-stevia (guest_start.sh). The stevia
#   package stays for its layouts, completers and settings schema.
# The two packages conflict, so the missing one is installed in the background after the other is removed
# (with no keyboard nothing can be typed to fix it); the keyboard loop below starts it once it is there.
NOSK=${ONEOS_DUX_OSK:-squeekboard}
case "$NOSK" in squeekboard|stevia) ;; *) NOSK=squeekboard ;; esac
if [ "$NOSK" = stevia ] && [ ! -x /usr/local/bin/phosh-osk-stevia ]; then
  echo "oneos-linux: no patched stevia in /usr/local/bin (the stock one cannot run on niri), using squeekboard"
  NOSK=squeekboard
fi
osk_bin() { case "$1" in stevia) echo /usr/local/bin/phosh-osk-stevia ;; *) echo "$1" ;; esac; }
osk_pkg_ok() { case "$1" in stevia) pacman -Q stevia hunspell-en_us >/dev/null 2>&1 ;; *) command -v squeekboard >/dev/null 2>&1 ;; esac; }
OSK_INSTALL=0
if ! osk_pkg_ok "$NOSK"; then
  OSK_INSTALL=1
  (
    echo "== $(date '+%T') the $NOSK package is not installed: installing it"
    pgrep -x pacman >/dev/null 2>&1 || rm -f /var/lib/pacman/db.lck
    w=0; until getent hosts archlinuxarm.org >/dev/null 2>&1 || [ $w -ge 24 ]; do w=$((w + 1)); sleep 5; done
    _other=squeekboard; [ "$NOSK" = squeekboard ] && _other=stevia
    pacman -Q "$_other" >/dev/null 2>&1 && { pacman -Rdd --noconfirm "$_other" && echo "== removed $_other"; }
    n=0
    until [ $n -ge 4 ]; do
      pacman -S --noconfirm --needed --disable-download-timeout "$NOSK" $( [ "$NOSK" = stevia ] && echo hunspell-en_us ) && { echo "== installed $NOSK"; exit 0; }
      n=$((n + 1)); sleep 10
    done
    echo "== $NOSK install failed"
  ) </dev/null > /tmp/osk-install.log 2>&1 &
fi
command -v gsettings >/dev/null 2>&1 &&
  as_user gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled true > /dev/null 2>&1 || true

# Dux defaults for OneOS: translucent bar, popups and launcher over niri's background blur
# (ext-background-effect-v1). Only keys you have not set are added; change them in Dux Settings > Appearance.
# ONEOS_DUX_BLUR=0 leaves Dux's own defaults (opaque, no blur).
DUX_SETTINGS="$UH/.config/dms/settings.json"
if [ "${ONEOS_DUX_BLUR:-1}" != 0 ] && command -v python3 >/dev/null 2>&1; then
  mkdir -p "${DUX_SETTINGS%/*}"
  python3 - "$DUX_SETTINGS" <<'PYDUX' > /tmp/dux-settings.log 2>&1 || true
import json, os, sys
p = sys.argv[1]
try:
    d = json.load(open(p))
except (OSError, ValueError):
    d = {}
want = {"blurEnabled": True, "popupTransparency": 0.8, "floatingWindowTransparency": 0.8,
        "foregroundLayerTransparency": 0.85, "floatingWindowForegroundTransparency": 0.85}
add = {k: v for k, v in want.items() if k not in d}
if add:
    d.update(add)
    t = p + ".oneos-new"
    with open(t, "w") as f:
        json.dump(d, f, indent=2)
    os.replace(t, p)
print("added:", sorted(add))
PYDUX
  [ "$U" != root ] && chown -R "$UIDN:$UIDN" "${DUX_SETTINGS%/*}" 2>/dev/null || true
fi

# Lock screen: Dux checks the password through PAM in its own (user) process, and the stock pam_unix needs the
# setuid unix_chkpwd, which the image strips (Knox KDP panics on setuid), so no password ever unlocked it.
# /etc/pam.d/dankshell (Dux's own service, used when present) goes through pam_oneos.so instead: oneos-hwd
# checks the password as root over D-Bus (org.oneos.Hardware.VerifyPassword). Without the module the lock
# cannot work at all, so Dux then is told not to follow logind's Lock (the only way it locks by itself).
PAM_ONEOS=/usr/lib/security/pam_oneos.so
if [ ! -f "$PAM_ONEOS" ] && [ -f /tmp/x400/sensors/pam_oneos.so ] && [ -d /usr/lib/security ]; then
  install -m 755 /tmp/x400/sensors/pam_oneos.so "$PAM_ONEOS" 2>/dev/null || true
fi
DUX_LOCK_OK=0
if [ -f "$PAM_ONEOS" ] && [ -d /etc/pam.d ]; then
  printf '%s\n' '#%PAM-1.0' '# OneOS: Dux lock screen through oneos-hwd (no setuid unix_chkpwd; see linux/session/dux.sh)' \
    'auth       sufficient   pam_oneos.so' 'auth       required     pam_deny.so' \
    'account    required     pam_permit.so' 'session    required     pam_permit.so' > /etc/pam.d/dankshell
  chmod 644 /etc/pam.d/dankshell
  DUX_LOCK_OK=1
else
  echo "oneos-linux: pam_oneos.so missing, Dux will not lock (its lock screen could not check a password)"
fi
# ONEOS_LOCKSCREEN=0 (the app's lock screen option) also keeps Dux from locking on logind's Lock.
DUX_LOGIND_LOCK=true
{ [ "$DUX_LOCK_OK" = 0 ] || [ "${ONEOS_LOCKSCREEN:-1}" = 0 ]; } && DUX_LOGIND_LOCK=false
if command -v python3 >/dev/null 2>&1; then
  python3 - "$DUX_SETTINGS" "$DUX_LOGIND_LOCK" <<'PYLOCK' >> /tmp/dux-settings.log 2>&1 || true
import json, os, sys
p, want = sys.argv[1], sys.argv[2] == "true"
try:
    d = json.load(open(p))
except (OSError, ValueError):
    d = {}
changed = False
if d.get("loginctlLockIntegration", True) != want:
    d["loginctlLockIntegration"] = want; changed = True
if d.get("lockPamPath"):
    d["lockPamPath"] = ""; changed = True
if changed:
    os.makedirs(os.path.dirname(p), exist_ok=True)
    t = p + ".oneos-new"
    with open(t, "w") as f:
        json.dump(d, f, indent=2)
    os.replace(t, p)
print("loginctlLockIntegration:", want)
PYLOCK
  [ "$U" != root ] && chown -R "$UIDN:$UIDN" "${DUX_SETTINGS%/*}" 2>/dev/null || true
fi

# ---- niri config ----
# ~/.config/niri/config.kdl is written by OneOS while its first line is the marker below; delete that line to
# keep your own edits. Dux writes its theme, layout and bind snippets to ~/.config/niri/dms/*.kdl.
case "$DISP_ROT" in 1) NT=90 ;; 2) NT=180 ;; 3) NT=270 ;; *) NT=normal ;; esac
NSCALE=${ONEOS_SCALE:-${DISPLAY_SCALE_DUX:-${DISPLAY_SCALE_GNOME:-2}}}
NMODE="${DISP_W}x${DISP_H}@${DISP_HZ}"; case "$DISP_HZ" in *.*) ;; *) NMODE="$NMODE.000" ;; esac
NCONF_DIR="$UH/.config/niri"
NCONF="$NCONF_DIR/config.kdl"
NMARK="// OneOS-managed niri config"
mkdir -p "$NCONF_DIR/dms"
for _inc in colors layout alttab binds outputs cursor windowrules input animations; do
  [ -f "$NCONF_DIR/dms/$_inc.kdl" ] || : > "$NCONF_DIR/dms/$_inc.kdl"
done
if [ ! -f "$NCONF" ] || [ "$(head -n 1 "$NCONF" 2>/dev/null)" = "$NMARK" ]; then
  _virt=""
  for _o in ${DISPLAY_DRM_DISABLE:-}; do _virt="${_virt}output \"$_o\" { off; }
"; done
  cat > "$NCONF" <<NIRICONF
$NMARK (delete this line to keep your own edits)
// Dux Shell on niri for a touch tablet: every window opens full width (swipe the Dux dock or use the
// overview to switch); two windows side by side with Mod+R. Dux settings live in its own Settings app.

input {
    keyboard {
        xkb { layout "${XKB_DEFAULT_LAYOUT:-us}"; }
        numlock
    }
    touch { map-to-output "$DRM_OUT"; }
    tablet { map-to-output "$DRM_OUT"; }
    touchpad { tap; natural-scroll; }
    warp-mouse-to-focus
}

output "$DRM_OUT" {
    mode "$NMODE"
    scale $NSCALE
    transform "$NT"
    position x=0 y=0
}
${_virt}
layout {
    gaps 8
    center-focused-column "never"
    always-center-single-column
    preset-column-widths {
        proportion 0.5
        proportion 1.0
    }
    default-column-width { proportion 1.0; }
    focus-ring { width 2; }
    border { off; }
}

cursor {
    hide-when-typing
    hide-after-inactive-ms 2000
}

hotkey-overlay { skip-at-startup; }
screenshot-path "~/Pictures/Screenshots/Screenshot from %Y-%m-%d %H-%M-%S.png"

environment {
    QT_QPA_PLATFORM "wayland"
    ELECTRON_OZONE_PLATFORM_HINT "auto"
    MOZ_ENABLE_WAYLAND "1"
}

spawn-at-startup "dms" "run"

window-rule {
    geometry-corner-radius 12
    clip-to-geometry true
}

binds {
    Mod+Space hotkey-overlay-title="App launcher" { spawn "dms" "ipc" "call" "spotlight" "toggle"; }
    Mod+A { spawn "dms" "ipc" "call" "spotlight" "toggle"; }
    Mod+N { spawn "dms" "ipc" "call" "notifications" "toggle"; }
    Mod+Comma { spawn "dms" "ipc" "call" "settings" "toggle"; }
    Mod+Alt+L { spawn "dms" "ipc" "call" "lock" "lock"; }
    Mod+Return { spawn "kgx"; }
    Mod+E { spawn "nautilus"; }
    Mod+Q repeat=false { close-window; }
    Mod+O repeat=false { toggle-overview; }
    Mod+F { maximize-column; }
    Mod+Shift+F { fullscreen-window; }
    Mod+R { switch-preset-column-width; }
    Mod+V { toggle-window-floating; }
    Mod+Left  { focus-column-left; }
    Mod+Right { focus-column-right; }
    Mod+Up    { focus-workspace-up; }
    Mod+Down  { focus-workspace-down; }
    Mod+Shift+Left  { move-column-left; }
    Mod+Shift+Right { move-column-right; }
    Mod+Shift+Up    { move-column-to-workspace-up; }
    Mod+Shift+Down  { move-column-to-workspace-down; }
    Alt+Tab { focus-window-previous; }
    Print { screenshot; }
    XF86AudioRaiseVolume allow-when-locked=true { spawn "dms" "ipc" "call" "audio" "increment" "5"; }
    XF86AudioLowerVolume allow-when-locked=true { spawn "dms" "ipc" "call" "audio" "decrement" "5"; }
    XF86AudioMute allow-when-locked=true { spawn "dms" "ipc" "call" "audio" "mute"; }
    XF86MonBrightnessUp allow-when-locked=true { spawn "dms" "ipc" "call" "brightness" "increment" "5" ""; }
    XF86MonBrightnessDown allow-when-locked=true { spawn "dms" "ipc" "call" "brightness" "decrement" "5" ""; }
    Mod+Shift+E { quit; }
}

include "oneos-gestures.kdl"
include "dms/colors.kdl"
include "dms/layout.kdl"
include "dms/alttab.kdl"
include "dms/binds.kdl"
include "dms/outputs.kdl"
include "dms/cursor.kdl"
include "dms/windowrules.kdl"
include "dms/input.kdl"
include "dms/animations.kdl"
NIRICONF
fi
# Touch gestures from the niri-tablet patch series (linux/niri/apply-niri-tablet.sh), in their own
# include: 3-finger drags resize the window (sideways) or switch workspaces (up/down), a 3-finger tap
# maximizes, a 4-finger tap opens the overview, 4-finger flick down closes and up fullscreens, hold then
# swipe moves the window; one finger from the bottom edge toggles the keyboard, from the top the
# overview, from the sides the next window. Stock niri rejects these nodes, so they are written only
# when the running niri accepts them. Remove the first line to keep your own edits.
GCONF="$NCONF_DIR/oneos-gestures.kdl"
GMARK="// OneOS-managed niri gestures"
if [ ! -f "$GCONF" ] || [ "$(head -n 1 "$GCONF" 2>/dev/null)" = "$GMARK" ]; then
  OSK_TOGGLE='v=$(busctl --user get-property sm.puri.OSK0 /sm/puri/OSK0 sm.puri.OSK0 Visible 2>/dev/null); case $v in *true) n=false ;; *) n=true ;; esac; busctl --user call sm.puri.OSK0 /sm/puri/OSK0 sm.puri.OSK0 SetVisible b $n'
  cat > "$GCONF.tablet" <<GESTURES
$GMARK
gestures {
    hot-corners { off; }
    touchscreen-swipe {
        fingers 3
        horizontal-swipe "resize-column"
        tap             { maximize-column; }
        tap-more        { toggle-overview; }
        swipe-more-down { close-window; }
        swipe-more-up   { fullscreen-window; }
        hold {
            left { move-column-left; }
            right { move-column-right; }
            up { move-window-to-workspace-up; }
            down { move-window-to-workspace-down; }
        }
    }
    touchscreen-edge-swipe {
        bottom { spawn-sh "$OSK_TOGGLE"; }
        top { toggle-overview; }
        left { focus-column-left; }
        right { focus-column-right; }
    }
}
GESTURES
  printf '%s\ngestures {\n    hot-corners { off; }\n}\n' "$GMARK" > "$GCONF.stock"
  printf 'include "%s"\n' "$GCONF.tablet" > "$GCONF.test"
  if niri validate -c "$GCONF.test" > /tmp/niri-gestures.log 2>&1; then
    mv -f "$GCONF.tablet" "$GCONF"; rm -f "$GCONF.stock"
  else
    echo "oneos-linux: this niri has no touchscreen gestures (not the niri-tablet build), see /tmp/niri-gestures.log"
    mv -f "$GCONF.stock" "$GCONF"; rm -f "$GCONF.tablet"
  fi
  rm -f "$GCONF.test"
fi
[ "$U" != root ] && chown -R "$UIDN:$UIDN" "$UH/.config/niri" 2>/dev/null || true
as_user niri validate -c "$NCONF" > /tmp/niri-validate.log 2>&1 || {
  echo "oneos-linux: niri config is invalid, see /tmp/niri-validate.log:"; tail -n 15 /tmp/niri-validate.log
}

# ---- start niri ----
NIRI_PRELOAD=""
[ -f /tmp/drm_filter_virtual.so ] && NIRI_PRELOAD=/tmp/drm_filter_virtual.so
NIRI_LOG=/tmp/niri.log
: > "$NIRI_LOG"
rm -f "$XDG_RUNTIME_DIR"/wayland-[0-9] "$XDG_RUNTIME_DIR"/wayland-[0-9].lock "$XDG_RUNTIME_DIR"/niri.*.sock "$XDG_RUNTIME_DIR/niri.sock"
_nlog=info; [ -e /tmp/x400-debug ] && _nlog=debug
# ONEOS_NIRI_LOG: a RUST_LOG filter, e.g. debug or niri=debug,smithay=debug
as_user env ${NIRI_PRELOAD:+LD_PRELOAD=$NIRI_PRELOAD} RUST_LOG="${ONEOS_NIRI_LOG:-niri=$_nlog}" XDG_CURRENT_DESKTOP=niri XDG_SESSION_DESKTOP=niri \
  niri -c "$NCONF" >> "$NIRI_LOG" 2>&1 &
SHELL_PID=$!
NWD=""
n=0
while [ $n -lt 75 ] && kill -0 "$SHELL_PID" 2>/dev/null; do
  for _s in "$XDG_RUNTIME_DIR"/wayland-[0-9]; do [ -S "$_s" ] && NWD=${_s##*/}; done
  [ -n "$NWD" ] && break
  sleep 0.2; n=$((n + 1))
done
if [ -z "$NWD" ]; then
  echo "== niri did not come up"; tail -n 40 "$NIRI_LOG"
  [ "${ONEOS_DUX_HOLD:-0}" = 1 ] && { : > /tmp/linux-drm-ready; while :; do sleep 60; done; }
  exit 1
fi
NSOCK=""
n=0; while [ $n -lt 25 ] && [ -z "$NSOCK" ]; do
  for _s in "$XDG_RUNTIME_DIR"/niri."$NWD".*.sock; do [ -S "$_s" ] && NSOCK=$_s; done
  [ -z "$NSOCK" ] && sleep 0.2; n=$((n + 1))
done
# A fixed name for niri's IPC socket: oneos-hwd's power key (niri msg power-off-monitors) and the rotation helper
[ -n "$NSOCK" ] && ln -sfn "$NSOCK" "$XDG_RUNTIME_DIR/niri.sock"
: > /tmp/linux-drm-ready
export WAYLAND_DISPLAY="$NWD" NIRI_SOCKET="$XDG_RUNTIME_DIR/niri.sock" XDG_CURRENT_DESKTOP=niri XDG_SESSION_DESKTOP=niri
export QT_QPA_PLATFORM=wayland GDK_BACKEND=wayland,x11 MOZ_ENABLE_WAYLAND=1
export ONEOS_ROTATE=${ONEOS_ROTATE:-${X400_ROTATE:-${DISPLAY_AUTO_ROTATE:-1}}}
export X400_ROTATE=$ONEOS_ROTATE

NIRI_EXPORT_VARS="WAYLAND_DISPLAY NIRI_SOCKET QT_QPA_PLATFORM GDK_BACKEND XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP XDG_SESSION_ID XDG_SEAT VK_DRIVER_FILES MESA_LOADER_DRIVER_OVERRIDE GALLIUM_DRIVER TU_DEBUG MOZ_ENABLE_WAYLAND"
if [ "$SD_USER" = 1 ]; then
  # shellcheck disable=SC2086
  as_user systemctl --user import-environment $NIRI_EXPORT_VARS 2>/dev/null || true
fi
DUAE_SD=""; [ "$SD_USER" = 1 ] && DUAE_SD=--systemd
# shellcheck disable=SC2086
command -v dbus-update-activation-environment >/dev/null && as_user dbus-update-activation-environment $DUAE_SD $NIRI_EXPORT_VARS 2>/dev/null || true

# On-screen keyboard, started here once the session bus and Wayland are both known, and kept running: a
# keyboard that exits is restarted, with a pause while one is being installed. Its output goes
# to /tmp/osk.log; /run/x400-return/dux-diag.txt (in the stage on the One UI side:
# data/user/0/com.fahadali.oneos.guest/files) gets a short report, readable from One UI without adb.
DIAG=/run/x400-return/dux-diag.txt
osk_report() {
  [ -d /run/x400-return ] || return 0
  {
    echo "== $(date '+%F %T') dux OSK report"
    echo "wanted: ${ONEOS_DUX_OSK:-squeekboard}, running: $1"
    echo "squeekboard: $(command -v squeekboard || echo not installed); stevia package: $(pacman -Q stevia 2>/dev/null || echo not installed); patched stevia: $(ls /usr/local/bin/phosh-osk-stevia 2>/dev/null || echo missing)"
    echo "processes: $(pgrep -a -u "$UIDN" -f 'squeekboard|stevia' 2>/dev/null | tr '\n' ';')"
    echo "OSK0 on the session bus: $(as_user env DBUS_SESSION_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS" busctl --user list 2>/dev/null | grep -c sm.puri.OSK0)"
    echo "screen-keyboard-enabled: $(as_user env DBUS_SESSION_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS" gsettings get org.gnome.desktop.a11y.applications screen-keyboard-enabled 2>&1)"
    echo "-- /tmp/osk-install.log (last 12)"; tail -n 12 /tmp/osk-install.log 2>/dev/null
    echo "-- /tmp/osk.log (last 25)"; tail -n 25 /tmp/osk.log 2>/dev/null
    echo "-- niri input method lines"; grep -aiE 'input.method|text.input|virtual.keyboard' "$NIRI_LOG" 2>/dev/null | tail -n 8
  } > "$DIAG.new" 2>&1 && mv -f "$DIAG.new" "$DIAG"
}
(
  osk=$NOSK; fails=0
  : > /tmp/osk.log
  while pidof niri >/dev/null 2>&1; do
    if ! osk_pkg_ok "$osk" || ! command -v "$(osk_bin "$osk")" >/dev/null 2>&1; then
      osk_report "none yet (installing: $OSK_INSTALL)"; sleep 10; continue
    fi
    t0=$(date +%s)
    echo "== $(date '+%T') starting $osk" >> /tmp/osk.log
    as_user env WAYLAND_DISPLAY="$WAYLAND_DISPLAY" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" \
      DBUS_SESSION_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS" XDG_CURRENT_DESKTOP=niri GDK_BACKEND=wayland \
      HOME="$UH" "$(osk_bin "$osk")" >> /tmp/osk.log 2>&1 &
    _okp=$!
    sleep 8; osk_report "$osk"
    wait "$_okp" 2>/dev/null
    echo "== $(date '+%T') $osk exited ($?)" >> /tmp/osk.log
    pidof niri >/dev/null 2>&1 || break
    if [ $(( $(date +%s) - t0 )) -lt 30 ]; then fails=$((fails + 1)); else fails=0; fi
    if [ "$fails" -ge 3 ] && [ "$osk" != squeekboard ]; then
      echo "== $osk keeps failing, falling back to squeekboard" >> /tmp/osk.log; osk=squeekboard; fails=0
    fi
    osk_report "$osk (restarting)"
    sleep 2
  done
) </dev/null >/dev/null 2>&1 &

# Samsung's panel switches its refresh only on a real mode change (see gnome.sh): bounce through another mode
# when the panel's rate is not the target's.
_want=${DISP_HZ%%.*}
_vrr=$(cut -d' ' -f1 /sys/class/lcd/panel/vrr 2>/dev/null)
if [ -n "$_vrr" ] && [ -n "$_want" ] && [ "$_vrr" != "$_want" ]; then
  _via=60; [ "$_want" = 60 ] && _via=120
  {
    echo "panel at ${_vrr} Hz, want ${_want}: through ${_via} Hz and back"
    as_user niri msg output "$DRM_OUT" mode "${DISP_W}x${DISP_H}@${_via}.000" && sleep 0.5 &&
      as_user niri msg output "$DRM_OUT" mode "$NMODE"
    echo "panel now: $(cat /sys/class/lcd/panel/vrr 2>/dev/null)"
  } > /tmp/niri-mode.log 2>&1 || true
fi

# Auto-rotate: niri has no accelerometer support; follow x400-sensord's net.hadess.SensorProxy (monitor-sensor
# claims the accelerometer and prints every change) and set the output transform. Touch follows the output
# (input.touch.map-to-output). On by default: the device profile's DISPLAY_AUTO_ROTATE is KWin's switch (0 on the
# Tab S9, where Plasma rotates through SensorProxy itself). ONEOS_DUX_ROTATE=0 turns it off;
# ~/.config/oneos-rotation-lock pauses it.
if [ "${ONEOS_DUX_ROTATE:-1}" != 0 ] && command -v monitor-sensor >/dev/null 2>&1; then
  (
    _last=""
    as_user stdbuf -oL monitor-sensor --accel 2>/dev/null | while IFS= read -r _l; do
      case "$_l" in
        *orientation*normal*) _t=normal ;;
        *orientation*left-up*) _t=90 ;;
        *orientation*right-up*) _t=270 ;;
        *orientation*bottom-up*) _t=180 ;;
        *) continue ;;
      esac
      [ -e "$UH/.config/oneos-rotation-lock" ] && continue
      [ "$_t" = "$_last" ] && continue
      as_user niri msg output "$DRM_OUT" transform "$_t" && _last=$_t
      echo "$(date +%T) $_t"
    done
  ) </dev/null > /tmp/niri-rotate.log 2>&1 &
fi

[ -x /usr/lib/xdg-desktop-portal-gnome ] && ! pidof xdg-desktop-portal-gnome >/dev/null 2>&1 && { as_user /usr/lib/xdg-desktop-portal-gnome > /tmp/xdp-gnome.log 2>&1 & }

grp sensors
grp shortcuts
grp input

if [ "${RUNSECS:-60}" = 0 ]; then
  while kill -0 "$SHELL_PID" 2>/dev/null; do sleep 5; done
  echo "== niri ended: the session ends"; tail -n 25 "$NIRI_LOG"
  # ONEOS_DUX_HOLD=1 (testing only): keep the session up after niri exits, to run niri again by hand
  if [ "${ONEOS_DUX_HOLD:-0}" = 1 ]; then
    echo "== ONEOS_DUX_HOLD=1: holding the session"
    while :; do sleep 60; done
  fi
  [ -n "$SEATD_PID" ] && kill "$SEATD_PID" 2>/dev/null
  exit 1
fi
sleep "${RUNSECS:-60}"
exit 0
