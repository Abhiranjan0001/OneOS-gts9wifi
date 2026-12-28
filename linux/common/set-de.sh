#!/bin/sh
# OneOS Linux: selects the desktop environment for the next Linux session.
# Usage: sh linux/common/set-de.sh <kde|cosmic|omarchy|gnome>
set -eu
DE=${1:-}
case "$DE" in
    kde|cosmic|omarchy|gnome) ;;
    *) echo "usage: $0 <kde|cosmic|omarchy|gnome>" >&2; exit 2 ;;
esac
SERIAL="${ANDROID_SERIAL:-$(adb get-serialno 2>/dev/null)}"
adb -s "$SERIAL" shell "su -c 'mkdir -p /data/local/tmp/oneos-linux/linux && printf \"%s\n\" $DE > /data/local/tmp/oneos-linux/linux/de && chmod 644 /data/local/tmp/oneos-linux/linux/de'"
echo "oneos-linux: desktop environment set to '$DE' for next session"
