// OneOS Linux: Fullscreen 3-point & automatic touchscreen calibration overlay for KWin Wayland
import QtQuick
import QtQuick.Window
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.plasma.plasma5support as Plasma5Support

Window {
    id: win
    title: "Touchscreen Calibration"
    visible: true
    visibility: Window.FullScreen
    color: "#070b14"

    // phases: "calibrating", "verify", "done", "error"
    property string phase: "calibrating"
    property int stepIdx: 0
    property var targets: [
        { x: 0.15, y: 0.15, label: "Top-Left" },
        { x: 0.85, y: 0.15, label: "Top-Right" },
        { x: 0.15, y: 0.85, label: "Bottom-Left" }
    ]
    property var samples: []
    property string prevMatrix: "1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1"
    property string solvedKwin: ""
    property string solvedLib: ""
    property bool snapped: false
    property string infoText: "Tap the glowing crosshair with your finger (3 points)"
    property string errorText: ""
    property int verifySec: 12
    property real testDotX: -100
    property real testDotY: -100

    function shQuote(s) { return "'" + s.replace(/'/g, "'\\''") + "'"; }

    function startWaitTap() {
        win.phase = "calibrating";
        win.errorText = "";
        exec.connectSource("/usr/local/bin/oneos-touch-cal-ctl wait-tap 25");
    }

    function restartWizard() {
        win.samples = [];
        win.stepIdx = 0;
        win.infoText = "Tap the glowing crosshair with your finger (3 points)";
        startWaitTap();
    }

    function revertAndExit(quitApp) {
        verifyTimer.stop();
        if (win.prevMatrix.length > 0) {
            exec.connectSource("/usr/local/bin/oneos-touch-cal-ctl revert " + shQuote(win.prevMatrix));
        }
        if (quitApp) Qt.quit();
        else restartWizard();
    }

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            var out = (data["stdout"] || "").trim();
            if (sourceName.indexOf("wait-tap") !== -1) {
                try {
                    var j = JSON.parse(out);
                    if (j.ok) {
                        var list = win.samples.slice();
                        list.push({ u: j.u, v: j.v });
                        win.samples = list;
                        if (win.stepIdx < 2) {
                            win.stepIdx += 1;
                            startWaitTap();
                        } else {
                            var args = [
                                list[0].u, list[0].v,
                                list[1].u, list[1].v,
                                list[2].u, list[2].v
                            ].join(" ");
                            exec.connectSource("/usr/local/bin/oneos-touch-cal-ctl solve-apply " + args);
                        }
                    } else {
                        win.phase = "error";
                        win.errorText = j.error || "Timed out waiting for touch";
                    }
                } catch (e) {
                    win.phase = "error";
                    win.errorText = "Failed reading touch device";
                }
            } else if (sourceName.indexOf("solve-apply") !== -1) {
                try {
                    var s = JSON.parse(out);
                    if (s.ok) {
                        win.prevMatrix = s.prev_matrix || win.prevMatrix;
                        win.solvedKwin = s.kwin_matrix;
                        win.solvedLib = s.libinput_matrix;
                        win.snapped = !!s.snapped;
                        win.verifySec = 12;
                        win.phase = "verify";
                        verifyTimer.start();
                    } else {
                        win.phase = "error";
                        win.errorText = s.error || "Invalid calibration points";
                    }
                } catch (e) {
                    win.phase = "error";
                    win.errorText = "Calibration solver failed";
                }
            } else if (sourceName.indexOf(" auto") !== -1) {
                try {
                    var a = JSON.parse(out);
                    if (a.ok) Qt.quit();
                } catch (e) {}
            } else if (sourceName.indexOf(" commit ") !== -1) {
                Qt.quit();
            }
            disconnectSource(sourceName);
        }
    }

    Timer {
        id: verifyTimer
        interval: 1000
        repeat: true
        onTriggered: {
            win.verifySec -= 1;
            if (win.verifySec <= 0) {
                win.revertAndExit(false);
            }
        }
    }

    Component.onCompleted: startWaitTap()

    // Live test surface during "verify" phase so user can tap anywhere and see exact alignment
    MouseArea {
        anchors.fill: parent
        enabled: win.phase === "verify"
        onPressed: (mouse) => { win.testDotX = mouse.x; win.testDotY = mouse.y; }
        onPositionChanged: (mouse) => { if (pressed) { win.testDotX = mouse.x; win.testDotY = mouse.y; } }
    }

    // Visual finger ripple dot during verify phase
    Rectangle {
        visible: win.phase === "verify" && win.testDotX >= 0
        x: win.testDotX - width / 2
        y: win.testDotY - height / 2
        width: 44; height: 44; radius: 22
        color: "#3322c55e"; border.color: "#22c55e"; border.width: 2
        z: 50
    }

    // Crosshair target for steps 0..2
    Item {
        visible: win.phase === "calibrating"
        x: win.width * win.targets[win.stepIdx].x - width / 2
        y: win.height * win.targets[win.stepIdx].y - height / 2
        width: 88; height: 88

        Rectangle {
            anchors.centerIn: parent
            width: 64; height: 64; radius: 32
            color: "#1e3a8a"
            border.color: "#60a5fa"; border.width: 3
        }
        Rectangle {
            anchors.centerIn: parent
            width: 88; height: 2; color: "#93c5fd"
        }
        Rectangle {
            anchors.centerIn: parent
            width: 2; height: 88; color: "#93c5fd"
        }
        Rectangle {
            anchors.centerIn: parent
            width: 12; height: 12; radius: 6; color: "#ffffff"
        }
    }

    // Center prompt card
    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 460)
        implicitHeight: cardCol.implicitHeight + 36
        radius: 16
        color: "#0f172a"
        border.color: "#1e293b"
        border.width: 1
        z: 10

        ColumnLayout {
            id: cardCol
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            Text {
                text: win.phase === "calibrating"
                      ? ("Touch Calibration (" + (win.stepIdx + 1) + " / 3)")
                      : (win.phase === "verify" ? "Verify Calibration" : "Calibration Issue")
                color: "#f8fafc"
                font.pixelSize: 20; font.bold: true
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
            }

            Text {
                visible: win.phase === "calibrating"
                text: "Tap the " + win.targets[win.stepIdx].label + " crosshair with your finger."
                color: "#cbd5e1"
                font.pixelSize: 14
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
            }

            Text {
                visible: win.phase === "verify"
                text: "Tap anywhere on the screen — the green circle should appear right under your finger.\nReverting automatically in " + win.verifySec + "s unless you confirm."
                color: "#cbd5e1"
                font.pixelSize: 13
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
            }

            Text {
                visible: win.phase === "verify"
                text: "Matrix (" + (win.snapped ? "exact 90° snap" : "affine") + "): " + win.solvedLib
                color: "#60a5fa"
                font.pixelSize: 11
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
            }

            Text {
                visible: win.phase === "error"
                text: win.errorText
                color: "#f87171"
                font.pixelSize: 13
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Controls.Button {
                    visible: win.phase === "verify"
                    text: "Keep Calibration"
                    highlighted: true
                    Layout.fillWidth: true
                    onClicked: {
                        verifyTimer.stop();
                        exec.connectSource("/usr/local/bin/oneos-touch-cal-ctl commit " +
                                           win.shQuote(win.solvedKwin) + " " + win.shQuote(win.solvedLib));
                    }
                }
                Controls.Button {
                    visible: win.phase === "verify" || win.phase === "error"
                    text: "Retry"
                    Layout.fillWidth: true
                    onClicked: win.revertAndExit(false)
                }
                Controls.Button {
                    visible: win.phase === "calibrating"
                    text: "Auto-Detect"
                    Layout.fillWidth: true
                    onClicked: exec.connectSource("/usr/local/bin/oneos-touch-cal-ctl auto")
                }
                Controls.Button {
                    text: "Cancel"
                    Layout.fillWidth: true
                    onClicked: win.revertAndExit(true)
                }
            }
        }
    }
}
