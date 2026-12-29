#!/system/bin/sh
# OneOS Linux (Galaxy Tab S9 Wi-Fi SM-X710): stops oneos_hw cleanly on return to One UI
# (releases any touchscreen EVIOCGRAB, turns torch LED off, stops vibrator, stops & closes IGnss).
OUT=${X400_HW_OUT:-/data/local/tmp/oneos-linux/rootfs/run/x400-hw}
PIDF="$OUT/hw.host.pid"
PIDS=""
if [ -f "$PIDF" ]; then
    P=$(cat "$PIDF" 2>/dev/null || true)
    [ -n "$P" ] && PIDS="$P"
    rm -f "$PIDF"
fi
for p in $(pidof oneos_hw 2>/dev/null || true); do
    PIDS="$PIDS $p"
done
for P in $PIDS; do
    if [ -n "$P" ] && kill -0 "$P" 2>/dev/null; then
        kill -TERM "$P" 2>/dev/null || true
    fi
done
n=0
while [ $n -lt 20 ] && pidof oneos_hw >/dev/null 2>&1; do
    n=$((n + 1)); sleep 0.1
done
for p in $(pidof oneos_hw 2>/dev/null || true); do
    kill -KILL "$p" 2>/dev/null || true
done
rm -f "$OUT/hw.sock"
PIDF="$OUT/cover-watch.pid"
if [ -f "$PIDF" ]; then
    P=$(cat "$PIDF" 2>/dev/null || true)
    [ -n "$P" ] && kill -TERM "$P" 2>/dev/null || true
    rm -f "$PIDF"
fi
for nf in /sys/class/input/event*/device/name; do
    [ -r "$nf" ] || continue
    nm=$(cat "$nf" 2>/dev/null || true)
    case "$nm" in
        sec_touchscreen|sec_e-pen)
            ev=${nf#/sys/class/input/}; ev=${ev%%/*}
            chmod 0660 "/dev/input/$ev" 2>/dev/null || true
            ;;
    esac
done
echo "sensors stop.sh: oneos_hw stopped"
