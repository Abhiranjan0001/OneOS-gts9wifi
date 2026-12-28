#!/system/bin/sh
# OneOS Linux (Galaxy Tab S9 Wi-Fi SM-X710): runs on Android side during return to One UI.
OUT=${X400_RADIO_OUT:-/data/local/tmp/oneos-linux/rootfs/run/x400-radio}
stop_host_daemon() {
    PIDF="$OUT/$1.host.pid"
    if [ -f "$PIDF" ]; then
        P=$(cat "$PIDF" 2>/dev/null || true)
        if [ -n "$P" ] && kill -0 "$P" 2>/dev/null; then
            kill -TERM "$P" 2>/dev/null || true
            n=0
            while [ $n -lt 25 ] && kill -0 "$P" 2>/dev/null; do
                n=$((n + 1)); sleep 0.1
            done
            kill -KILL "$P" 2>/dev/null || true
        fi
        rm -f "$PIDF"
    fi
}
stop_host_daemon bthci
if [ -x /system/bin/iptables ]; then
    /system/bin/iptables -D tetherctrl_FORWARD -i wlan0 -j ACCEPT 2>/dev/null || true
    /system/bin/iptables -D tetherctrl_FORWARD -o wlan0 -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
fi
echo 0 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true
rm -f "$OUT/bthci.sock"
echo "radio stop.sh: oneos_bthci stopped"
