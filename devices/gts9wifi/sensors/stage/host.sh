#!/system/bin/sh
# OneOS Linux (Galaxy Tab S9 Wi-Fi SM-X710): Android-side hardware bridge for
# Vibrator (IVibrator), Rear Flashlight LED (PM8350C led:torch_0),
# Fingerprint (IFingerprint), and GNSS/GPS (IGnss).
OUT=${X400_HW_OUT:-/data/local/tmp/oneos-linux/rootfs/run/x400-hw}
DIR=$(cd "$(dirname "$0")" && pwd)
[ -x "$DIR/oneos_hw" ] || exit 0
mkdir -p "$OUT" && chmod 755 "$OUT" || exit 1
rm -f "$OUT/hw.sock" "$OUT/hw.host.pid"
"$DIR/oneos_hw" --socket "$OUT/hw.sock" --pidfile "$OUT/hw.host.pid" </dev/null > "$OUT/hw-host.log" 2>&1 &
HWPID=$!
echo "$HWPID" > "$OUT/hw.host.pid"
chmod 600 "$OUT/hw.host.pid"
echo "sensors host.sh: oneos_hw started ($HWPID) on $OUT/hw.sock"
