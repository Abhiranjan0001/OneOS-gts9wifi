// OneOS Linux (Galaxy Tab S9 Wi-Fi SM-X710): Security Manager (PIN/Password, Auto-Lock & Fingerprint)
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as Plasma5Support

Kirigami.ApplicationWindow {
    id: win
    title: "Security (PIN & Fingerprint)"
    width: 560
    height: 680
    visible: true

    property bool autoLock: true
    property int lockTimeout: 5
    property bool fpAvailable: false
    property int fpEnrolled: 0
    property bool fpTesting: false
    property string pinMsg: ""
    property bool pinOk: false
    property string fpMsg: ""

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            var out = (data["stdout"] || "").trim();
            try {
                var j = JSON.parse(out);
                if (sourceName.indexOf("status") !== -1) {
                    win.autoLock = !!j.autolock;
                    win.lockTimeout = j.timeout || 5;
                    win.fpAvailable = !!j.fp_available;
                    win.fpEnrolled = j.fp_enrolled || 0;
                } else if (sourceName.indexOf("change-pin") !== -1) {
                    win.pinOk = !!j.ok;
                    win.pinMsg = j.msg || "";
                    if (win.pinOk) {
                        oldField.text = "";
                        newField.text = "";
                        cfmField.text = "";
                    }
                } else if (sourceName.indexOf("test-fp") !== -1) {
                    win.fpTesting = false;
                    if (j.matched) win.fpMsg = "✓ Fingerprint recognized (ID " + j.enrollment_id + ")";
                    else if (j.status === "timeout") win.fpMsg = "Timed out waiting for finger";
                    else win.fpMsg = "✗ Fingerprint not recognized (" + (j.status || "error") + ")";
                }
            } catch (e) {
                if (sourceName.indexOf("test-fp") !== -1) {
                    win.fpTesting = false;
                    win.fpMsg = "Error testing sensor";
                }
            }
            disconnectSource(sourceName);
        }
    }

    function shQuote(s) { return "'" + s.replace(/'/g, "'\\''") + "'"; }
    function refresh() { exec.connectSource("/usr/local/bin/oneos-security-ctl status"); }
    function saveLock(al, to) {
        win.autoLock = al;
        win.lockTimeout = to;
        exec.connectSource("/usr/local/bin/oneos-security-ctl set-lock " + (al ? "1" : "0") + " " + to);
    }

    Component.onCompleted: refresh()

    pageStack.initialPage: Kirigami.ScrollablePage {
        title: "Security"

        ColumnLayout {
            spacing: 14
            width: parent.width

            Kirigami.Heading { text: "Screen Lock"; level: 3 }

            RowLayout {
                Layout.fillWidth: true
                Controls.Label { text: "Auto-lock"; Layout.fillWidth: true }
                Controls.Switch {
                    checked: win.autoLock
                    onToggled: win.saveLock(checked, win.lockTimeout)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Controls.Label { text: "Timeout:"; font.pointSize: 9 }
                Repeater {
                    model: [1, 2, 5, 15]
                    delegate: Controls.Button {
                        text: modelData + "m"
                        highlighted: win.lockTimeout === modelData
                        Layout.fillWidth: true
                        onClicked: win.saveLock(win.autoLock, modelData)
                    }
                }
            }

            Controls.Button {
                text: "Lock screen now"
                icon.name: "system-lock-screen"
                Layout.fillWidth: true
                onClicked: exec.connectSource("/usr/local/bin/oneos-security-ctl lock-now")
            }

            Kirigami.Separator { Layout.fillWidth: true }

            Kirigami.Heading { text: "Change PIN or password"; level: 3 }

            Controls.TextField {
                id: oldField
                placeholderText: "Current PIN or password (default: 147147)"
                echoMode: TextInput.Password
                Layout.fillWidth: true
            }
            Controls.TextField {
                id: newField
                placeholderText: "New PIN or password (min. 4 chars)"
                echoMode: TextInput.Password
                Layout.fillWidth: true
            }
            Controls.TextField {
                id: cfmField
                placeholderText: "Confirm new PIN or password"
                echoMode: TextInput.Password
                Layout.fillWidth: true
            }

            Controls.Button {
                text: "Save new PIN"
                icon.name: "dialog-ok-apply"
                Layout.fillWidth: true
                onClicked: {
                    if (newField.text.length < 4) {
                        win.pinOk = false;
                        win.pinMsg = "New PIN must be at least 4 characters";
                        return;
                    }
                    if (newField.text !== cfmField.text) {
                        win.pinOk = false;
                        win.pinMsg = "New PINs do not match";
                        return;
                    }
                    win.pinMsg = "Updating...";
                    exec.connectSource("/usr/local/bin/oneos-security-ctl change-pin " +
                                       win.shQuote(oldField.text) + " " + win.shQuote(newField.text));
                }
            }

            Controls.Label {
                visible: win.pinMsg.length > 0
                text: win.pinMsg
                color: win.pinOk ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            Kirigami.Separator { Layout.fillWidth: true }

            Kirigami.Heading { text: "Under-Display Fingerprint (UDFPS)"; level: 3 }

            Controls.Label {
                text: win.fpAvailable
                      ? ("Sensor active · Enrolled in TrustZone: " + win.fpEnrolled)
                      : "Fingerprint sensor unavailable"
                font.bold: true
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            Controls.Label {
                text: "Initial enrollment requires TrustZone/Gatekeeper signing in One UI. Once enrolled in One UI, Plasma Mobile automatically uses it alongside your PIN on the lock screen."
                opacity: 0.78
                font.pointSize: 9
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            Controls.Button {
                text: win.fpTesting ? "Place your finger on the sensor..." : "Test fingerprint now"
                icon.name: "fingerprint"
                enabled: win.fpAvailable && !win.fpTesting
                Layout.fillWidth: true
                onClicked: {
                    win.fpTesting = true;
                    win.fpMsg = "Place your finger on the optical sensor area (10s)...";
                    exec.connectSource("/usr/local/bin/oneos-security-ctl test-fp");
                }
            }

            Controls.Label {
                visible: win.fpMsg.length > 0
                text: win.fpMsg
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }
    }
}
