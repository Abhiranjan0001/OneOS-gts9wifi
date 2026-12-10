// OneOS Linux (Galaxy Tab S9 Wi-Fi SM-X710): Unified OneOS Settings (Security PIN/FP · Hardware & Display)
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as Plasma5Support

Kirigami.ApplicationWindow {
    id: win
    title: "OneOS Settings"
    width: 640
    height: 680
    visible: true

    property int tabIndex: 0

    // --- Security state ---
    property bool autoLock: true
    property int lockTimeout: 5
    property bool fpAvailable: false
    property int fpEnrolled: 0
    property bool fpTesting: false
    property string pinMsg: ""
    property bool pinOk: false
    property string fpMsg: ""

    // --- Hardware & Display state ---
    property bool abEnabled: true
    property bool torchEnabled: false
    property string dolbyMode: "auto"
    property string lastDolbyProfile: "auto"
    property bool dpConnected: false
    property string dpMode: ""
    property string hwMsg: ""
    property bool confirmOneUI: false
    property bool returningOneUI: false

    function shQuote(s) { return "'" + s.replace(/'/g, "'\\''") + "'"; }

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            var out = (data["stdout"] || "").trim();
            if (sourceName.indexOf("oneos-security-ctl status") !== -1) {
                try {
                    var j = JSON.parse(out);
                    win.autoLock = !!j.autolock;
                    win.lockTimeout = j.timeout || 5;
                    win.fpAvailable = !!j.fp_available;
                    win.fpEnrolled = j.fp_enrolled || 0;
                } catch (e) {}
            } else if (sourceName.indexOf("oneos-security-ctl change-pin") !== -1) {
                try {
                    var r = JSON.parse(out);
                    win.pinOk = !!r.ok;
                    win.pinMsg = r.msg || "";
                    if (win.pinOk) { oldField.text = ""; newField.text = ""; cfmField.text = ""; }
                } catch (e) {}
            } else if (sourceName.indexOf("oneos-security-ctl test-fp") !== -1) {
                win.fpTesting = false;
                try {
                    var f = JSON.parse(out);
                    if (f.matched) win.fpMsg = "✓ Fingerprint recognized (ID " + f.enrollment_id + ")";
                    else if (f.status === "timeout") win.fpMsg = "Timed out waiting for finger";
                    else win.fpMsg = "✗ Fingerprint not recognized (" + (f.status || "error") + ")";
                } catch (e) { win.fpMsg = "Error testing sensor"; }
            } else if (sourceName.indexOf("--autobrightness") !== -1) {
                if (out === "1" || out === "0") win.abEnabled = (out === "1");
            } else if (sourceName.indexOf("--torch") !== -1) {
                if (out === "1" || out === "0") win.torchEnabled = (out === "1");
            } else if (sourceName.indexOf("--dolby") !== -1) {
                if (out === "off" || out === "auto" || out === "movie" || out === "music" || out === "voice") {
                    win.dolbyMode = out;
                    if (out !== "off") win.lastDolbyProfile = out;
                }
            } else if (sourceName.indexOf("oneos-display-ctl status") !== -1) {
                try {
                    var d = JSON.parse(out);
                    win.dpConnected = !!d.connected;
                    win.dpMode = d.mode || "";
                } catch (e) {}
            } else if (sourceName.indexOf("oneos-display-ctl") !== -1 && out === "ok") {
                win.hwMsg = "External display updated";
                hwMsgTimer.restart();
            }
            disconnectSource(sourceName);
        }
    }

    Timer { id: hwMsgTimer; interval: 2200; onTriggered: win.hwMsg = "" }

    function refreshAll() {
        exec.connectSource("/usr/local/bin/oneos-security-ctl status");
        exec.connectSource("/usr/local/bin/oneos-display-ctl status");
        exec.connectSource("/tmp/x400/sensors/oneos-hwd --autobrightness status");
        exec.connectSource("/tmp/x400/sensors/oneos-hwd --torch status");
        exec.connectSource("/tmp/x400/sensors/oneos-hwd --dolby status");
    }

    function saveLock(al, to) {
        win.autoLock = al;
        win.lockTimeout = to;
        exec.connectSource("/usr/local/bin/oneos-security-ctl set-lock " + (al ? "1" : "0") + " " + to);
    }

    Component.onCompleted: refreshAll()

    pageStack.initialPage: Kirigami.Page {
        title: "OneOS Settings (Tab S9)"
        padding: 0

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            Controls.TabBar {
                id: tabBar
                Layout.fillWidth: true
                currentIndex: win.tabIndex
                onCurrentIndexChanged: win.tabIndex = currentIndex

                Controls.TabButton { text: "Security"; icon.name: "preferences-desktop-user-password" }
                Controls.TabButton { text: "Hardware"; icon.name: "video-display" }
            }

            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: win.tabIndex

                // ================= TAB 0: Security (PIN & Fingerprint) =================
                Controls.ScrollView {
                    contentWidth: availableWidth
                    ColumnLayout {
                        width: parent.width - 24
                        x: 12; y: 12
                        spacing: 12

                        Kirigami.Heading { text: "Screen Lock"; level: 3 }
                        RowLayout {
                            Layout.fillWidth: true
                            Controls.Label { text: "Auto-lock"; Layout.fillWidth: true }
                            Controls.Switch { checked: win.autoLock; onToggled: win.saveLock(checked, win.lockTimeout) }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 4
                            Controls.Label { text: "Timeout:"; font.pointSize: 9 }
                            Repeater {
                                model: [1, 2, 5, 15]
                                delegate: Controls.Button {
                                    text: modelData + "m"; highlighted: win.lockTimeout === modelData; Layout.fillWidth: true
                                    onClicked: win.saveLock(win.autoLock, modelData)
                                }
                            }
                        }
                        Controls.Button {
                            text: "Lock screen now"; icon.name: "system-lock-screen"; Layout.fillWidth: true
                            onClicked: exec.connectSource("/usr/local/bin/oneos-security-ctl lock-now")
                        }

                        Kirigami.Separator { Layout.fillWidth: true }
                        Kirigami.Heading { text: "Change PIN or password"; level: 3 }
                        Controls.TextField {
                            id: oldField; placeholderText: "Current PIN (default: 147147)"
                            echoMode: TextInput.Password; Layout.fillWidth: true
                        }
                        Controls.TextField {
                            id: newField; placeholderText: "New PIN or password (min. 4 chars)"
                            echoMode: TextInput.Password; Layout.fillWidth: true
                        }
                        Controls.TextField {
                            id: cfmField; placeholderText: "Confirm new PIN"
                            echoMode: TextInput.Password; Layout.fillWidth: true
                        }
                        Controls.Button {
                            text: "Save new PIN"; icon.name: "dialog-ok-apply"; Layout.fillWidth: true
                            onClicked: {
                                if (newField.text.length < 4) { win.pinOk = false; win.pinMsg = "Minimum 4 characters"; return; }
                                if (newField.text !== cfmField.text) { win.pinOk = false; win.pinMsg = "New PINs do not match"; return; }
                                win.pinMsg = "Updating...";
                                exec.connectSource("/usr/local/bin/oneos-security-ctl change-pin " +
                                                   win.shQuote(oldField.text) + " " + win.shQuote(newField.text));
                            }
                        }
                        Controls.Label {
                            visible: win.pinMsg.length > 0; text: win.pinMsg
                            color: win.pinOk ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor
                            wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }

                        Kirigami.Separator { Layout.fillWidth: true }
                        Kirigami.Heading { text: "Under-Display Fingerprint (UDFPS)"; level: 3 }
                        Controls.Label {
                            text: win.fpAvailable
                                  ? ("Sensor active · Enrolled fingerprints: " + win.fpEnrolled)
                                  : "Fingerprint sensor unavailable"
                            font.bold: true; Layout.fillWidth: true
                        }
                        Controls.Label {
                            text: "Enroll your fingerprint in One UI; when returning to Plasma, the lockscreen prompt appears automatically so you can unlock with your finger or PIN."
                            opacity: 0.78; font.pointSize: 9; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                        Controls.Button {
                            text: win.fpTesting ? "Place your finger on the sensor..." : "Test fingerprint now"
                            icon.name: "fingerprint"; enabled: win.fpAvailable && !win.fpTesting; Layout.fillWidth: true
                            onClicked: {
                                win.fpTesting = true;
                                win.fpMsg = "Place your finger on the optical sensor area (10s)...";
                                exec.connectSource("/usr/local/bin/oneos-security-ctl test-fp");
                            }
                        }
                        Controls.Label {
                            visible: win.fpMsg.length > 0; text: win.fpMsg
                            wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                        Item { height: 24 }
                    }
                }

                // ================= TAB 1: Hardware & External Display =================
                Controls.ScrollView {
                    contentWidth: availableWidth
                    ColumnLayout {
                        width: parent.width - 24
                        x: 12; y: 12
                        spacing: 12

                        Kirigami.Heading { text: "USB-C External Display (DP-1)"; level: 3 }
                        Controls.Label {
                            text: win.dpConnected
                                  ? ("Connected · " + (win.dpMode || "DisplayPort"))
                                  : "No external monitor connected"
                            font.bold: true
                            color: win.dpConnected ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.disabledTextColor
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Controls.Button { text: "DeX Dual"; Layout.fillWidth: true; onClicked: exec.connectSource("/usr/local/bin/oneos-display-ctl dex-dual") }
                            Controls.Button { text: "Extend →"; Layout.fillWidth: true; onClicked: exec.connectSource("/usr/local/bin/oneos-display-ctl extend-right") }
                        }
                        Controls.Button {
                            text: "Open DeX Touchpad"; icon.name: "input-touchpad"; Layout.fillWidth: true
                            onClicked: exec.connectSource("/usr/local/bin/oneos-dex-pad &")
                        }
                        Controls.Button {
                            visible: win.dpConnected
                            text: "External display only (turn off tablet screen)"
                            icon.name: "video-display"
                            Layout.fillWidth: true
                            onClicked: exec.connectSource("/usr/local/bin/oneos-display-ctl dex-only")
                        }
                        Controls.Label {
                            visible: win.hwMsg.length > 0; text: win.hwMsg
                            color: Kirigami.Theme.positiveTextColor; font.pointSize: 9
                        }

                        Kirigami.Separator { Layout.fillWidth: true }
                        Kirigami.Heading { text: "Galaxy Tab S9 Hardware"; level: 3 }

                        RowLayout {
                            Layout.fillWidth: true
                            Controls.Label { text: "Auto-brightness (ambient sensor)"; Layout.fillWidth: true }
                            Controls.Switch {
                                checked: win.abEnabled
                                onToggled: exec.connectSource("/tmp/x400/sensors/oneos-hwd --autobrightness " + (checked ? "on" : "off"))
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Controls.Label { text: "Rear LED flashlight"; Layout.fillWidth: true }
                            Controls.Switch {
                                checked: win.torchEnabled
                                onToggled: exec.connectSource("/tmp/x400/sensors/oneos-hwd --torch " + (checked ? "on" : "off"))
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Controls.Button {
                                text: "Calibrate Touchscreen"
                                icon.name: "input-touchscreen"
                                Layout.fillWidth: true
                                onClicked: exec.connectSource("/usr/local/bin/oneos-touch-cal &")
                            }
                            Controls.Button {
                                text: "Auto-Detect Touch"
                                Layout.fillWidth: true
                                onClicked: {
                                    exec.connectSource("/usr/local/bin/oneos-touch-cal-ctl auto");
                                    win.hwMsg = "Touch calibration auto-detected";
                                    hwMsgTimer.restart();
                                }
                            }
                        }

                        Kirigami.Separator { Layout.fillWidth: true }
                        Kirigami.Heading { text: "Audio · Dolby Atmos"; level: 3 }
                        RowLayout {
                            Layout.fillWidth: true
                            Controls.Label { text: "Dolby Atmos (Samsung DAX3)"; Layout.fillWidth: true }
                            Controls.Switch {
                                checked: win.dolbyMode !== "off"
                                onToggled: {
                                    var target = checked ? (win.lastDolbyProfile || "auto") : "off";
                                    win.dolbyMode = target;
                                    exec.connectSource("/tmp/x400/sensors/oneos-hwd --dolby " + target);
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 4
                            enabled: win.dolbyMode !== "off"
                            opacity: enabled ? 1.0 : 0.45
                            Repeater {
                                model: [
                                    { id: "auto",  label: "Auto" },
                                    { id: "movie", label: "Movie" },
                                    { id: "music", label: "Music" },
                                    { id: "voice", label: "Voice" }
                                ]
                                delegate: Controls.Button {
                                    required property var modelData
                                    text: modelData.label
                                    highlighted: win.dolbyMode === modelData.id
                                    Layout.fillWidth: true
                                    onClicked: {
                                        win.dolbyMode = modelData.id;
                                        win.lastDolbyProfile = modelData.id;
                                        exec.connectSource("/tmp/x400/sensors/oneos-hwd --dolby " + modelData.id);
                                    }
                                }
                            }
                        }
                        Controls.Label {
                            text: "Uses the native Dolby Atmos engine on the quad CS35L45 speakers and USB-C/Bluetooth headphones."
                            opacity: 0.78; font.pointSize: 9; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }

                        Kirigami.Separator { Layout.fillWidth: true }
                        Kirigami.Heading { text: "System · One UI"; level: 3 }
                        Controls.Label {
                            text: "Closes Plasma Mobile and switches back to Samsung One UI in-place (without rebooting). All your Linux files and settings are preserved."
                            opacity: 0.78; font.pointSize: 9; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                        Controls.Button {
                            visible: !win.confirmOneUI && !win.returningOneUI
                            text: "Return to One UI"
                            icon.name: "system-log-out"
                            Layout.fillWidth: true
                            onClicked: win.confirmOneUI = true
                        }
                        RowLayout {
                            visible: win.confirmOneUI && !win.returningOneUI
                            Layout.fillWidth: true; spacing: 8
                            Controls.Button {
                                text: "Cancel"
                                Layout.fillWidth: true
                                onClicked: win.confirmOneUI = false
                            }
                            Controls.Button {
                                text: "Yes, return now"
                                icon.name: "dialog-ok-apply"
                                highlighted: true
                                Layout.fillWidth: true
                                onClicked: {
                                    win.confirmOneUI = false;
                                    win.returningOneUI = true;
                                    exec.connectSource("DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket /tmp/x400/sensors/oneos-hwd --return-oneui");
                                }
                            }
                        }
                        Controls.Label {
                            visible: win.returningOneUI
                            text: "Returning to One UI... (the screen will go black for a few seconds)"
                            color: Kirigami.Theme.positiveTextColor
                            font.bold: true; wrapMode: Text.WordWrap; Layout.fillWidth: true
                        }
                        Item { height: 24 }
                    }
                }
            }
        }
    }
}
