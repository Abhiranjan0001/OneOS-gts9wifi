#!/system/bin/sh
# Run from One UI as root (Termux: su -c "sh ~/collect-logs.sh"). Gathers the OneOS Linux logs into
# /sdcard/Download/oneos-logs-<time>.tar.gz. Read only: the Linux image is mounted read-only, only if it
# is not mounted already, and unmounted again.
S=/data/local/tmp/oneos-linux
BB=/data/adb/ksu/bin/busybox
[ -x "$BB" ] || BB=/data/adb/ap/bin/busybox
[ -x "$BB" ] || BB=/data/adb/magisk/busybox
T=/data/local/tmp/oneos-logs.$$
OUT=/sdcard/Download/oneos-logs-$(date +%Y%m%d-%H%M%S).tar.gz
rm -rf "$T"; mkdir -p "$T/stage" "$T/guest"

# Host side: session logs, takeover, return, diag captures.
for d in "$S/data/x400/logs" /data/local/tmp/oneos-linux_logs "$S/diag_return"; do
    [ -d "$d" ] && cp -r "$d" "$T/stage/" 2>/dev/null
done
for f in "$S"/data/*.log "$S"/*.log /data/local/tmp/oneos-linux-return.log "$S"/diag_*; do
    [ -f "$f" ] && cp "$f" "$T/stage/" 2>/dev/null
done

# Guest /tmp (oneos-hwd-sys.log, keys.log, sensord.log, gnome-shell, switcheroo...).
copy_guest() {
    for f in "$1"/tmp/*.log "$1"/tmp/*.txt; do [ -f "$f" ] && cp "$f" "$T/guest/" 2>/dev/null; done
    [ -d "$1/home/x400/.cache" ] && find "$1/home/x400/.cache" -maxdepth 2 -name '*.log' -size -4M \
        -exec cp {} "$T/guest/" \; 2>/dev/null
}
MNT=""
if ls "$S/rootfs/tmp" >/dev/null 2>&1 && [ -n "$(ls "$S/rootfs/tmp" 2>/dev/null)" ]; then
    copy_guest "$S/rootfs"
else
    for img in "$S/system.raw" "$S"/*.ext4 "$S"/rootfs.img; do
        [ -f "$img" ] || continue
        MNT=/data/local/tmp/oneos-logs-mnt.$$; mkdir -p "$MNT"
        if "$BB" mount -o ro,noload,loop "$img" "$MNT" 2>/dev/null || "$BB" mount -o ro,loop "$img" "$MNT" 2>/dev/null; then
            echo "read guest logs from $img (read-only)"
            copy_guest "$MNT"
            "$BB" umount "$MNT" 2>/dev/null || "$BB" umount -l "$MNT" 2>/dev/null
            break
        fi
    done
    [ -n "$MNT" ] && rmdir "$MNT" 2>/dev/null
fi

dmesg 2>/dev/null | tail -n 3000 > "$T/stage/dmesg-oneui.txt"
cat /proc/last_kmsg > "$T/stage/last_kmsg.txt" 2>/dev/null
ls -la "$S" "$S/data" > "$T/stage/ls.txt" 2>&1

cd /data/local/tmp && "$BB" tar czf "$OUT" "$(basename "$T")" && rm -rf "$T"
chmod 644 "$OUT" 2>/dev/null
echo "saved $OUT ($(du -h "$OUT" | cut -f1)); guest logs: $(tar tzf "$OUT" 2>/dev/null | grep -c /guest/.)"
