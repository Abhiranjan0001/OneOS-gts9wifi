#!/bin/sh
# Runs in the guest as root (session-inner.sh, `grp shortcuts`); X400_HOME is the desktop user's home (/root when the desktop runs as root). Puts three shortcuts where the user finds them, idempotently (the root is persistent,
# so what is here from an earlier session stays and is replaced by the current text):
#   Desktop/One UI           opens One UI's shared storage (/mnt/oneui, guest_start.sh) in Dolphin
#   Desktop/Return to One UI  asks for confirmation (return-oneui.sh) and brings One UI back
#   a "One UI" entry in Dolphin's Places panel (~/.local/share/user-places.xbel)
G=${X400_SHORTCUTS_G:-/tmp/x400/shortcuts}
H=${X400_HOME:-/root}
D=$H/Desktop
mkdir -p "$D"
cat > "$D/oneui.desktop" <<EOT
[Desktop Entry]
Type=Application
Name=One UI
Comment=One UI files (DCIM, Download, Documents...), lectura y escritura
Icon=smartphone
Exec=xdg-open /mnt/oneui
Terminal=false
Categories=Utility;
EOT
rm -f "$D/volver-a-oneui.desktop" "$H/.local/share/applications/volver-a-oneui.desktop"
cat > "$D/return-to-oneui.desktop" <<EOT
[Desktop Entry]
Type=Application
Name=Return to One UI
Comment=Close the Linux desktop and return to One UI (asks confirmation)
Icon=system-log-out
Exec=sh $G/return-oneui.sh
Terminal=false
Categories=System;
EOT
chmod 755 "$D/oneui.desktop" "$D/return-to-oneui.desktop"
APPDIR=$H/.local/share/applications
mkdir -p "$APPDIR"
cp -f "$D/oneui.desktop" "$D/return-to-oneui.desktop" "$APPDIR/"
[ "$H" != /root ] && chown -R "$(stat -c %u "$H"):$(stat -c %g "$H")" "$APPDIR" 2>/dev/null || true
P=$H/.local/share/user-places.xbel
if [ -f "$P" ] && ! grep -q 'file:///mnt/oneui' "$P"; then
  python3 - "$P" <<'EOT'
import sys
p = sys.argv[1]
s = open(p).read()
entry = ''' <bookmark href="file:///mnt/oneui">
  <title>One UI</title>
  <info>
   <metadata owner="http://freedesktop.org">
    <bookmark:icon name="smartphone"/>
   </metadata>
   <metadata owner="http://www.kde.org">
    <ID>x400-oneui/0</ID>
    <isSystemItem>false</isSystemItem>
   </metadata>
  </info>
 </bookmark>
'''
i = s.rindex('</xbel>')
open(p, 'w').write(s[:i] + entry + s[i:])
EOT
fi
[ "$H" != /root ] && chown "$(stat -c %u "$H"):$(stat -c %g "$H")" "$D" "$D/oneui.desktop" "$D/return-to-oneui.desktop" "$P" 2>/dev/null
exit 0
