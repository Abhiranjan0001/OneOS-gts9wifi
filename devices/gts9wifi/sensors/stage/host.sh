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

# Cover detection off: a Book Cover (or any magnet near the hall sensors) makes the kernel put the
# touch IC in cover mode, and the screen stops taking fingers. Linux has no use for it, so tell the
# IC "no cover" at start and again whenever a hall sensor changes. Touch "keep-cover-detect" here to keep it.
TSP=/sys/class/sec/tsp
if [ ! -f "$DIR/keep-cover-detect" ] && [ -w "$TSP/cmd" ]; then
    (
        trap "exit 0" TERM
        last=""
        while :; do
            now="$(cat /sys/class/sec/hall_ic/hall_detect /sys/class/sec/hall_ic/hall_wacom_detect 2>/dev/null | tr "\n" " ")"
            if [ "$now" != "$last" ]; then
                [ -n "$last" ] && sleep 0.3
                echo clear_cover_mode,0 > "$TSP/cmd" 2>/dev/null
                echo "cover: hall [$now] -> touch cover mode off ($(cat "$TSP/cmd_result" 2>/dev/null))"
                last=$now
            fi
            sleep 0.5
        done
    ) </dev/null >> "$OUT/cover-watch.log" 2>&1 &
    echo "$!" > "$OUT/cover-watch.pid"
    chmod 600 "$OUT/cover-watch.pid"
    echo "sensors host.sh: cover detection off (watcher $!)"
fi
