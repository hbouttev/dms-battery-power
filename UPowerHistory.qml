import QtQuick
import Quickshell.Io
import "logic/Power.js" as P

// A battery's rate history, as UPower records it: about every 30 seconds, from the design
// voltage, over days. Read with gdbus, since UPower answers GetHistory without root and
// plugins have no D-Bus API of their own. Fetched while active, and again every minute.
Item {
    id: root

    property string nativePath: ""
    property int spanSeconds: 3600
    // The most points UPower returns; it averages them over the span.
    property int resolution: 240
    property bool active: false

    // P.ChartPoint[], oldest first
    property var points: []
    property real fetchedAt: 0
    property bool failed: false
    // gdbus is not installed: no use asking again.
    property bool missingTool: false
    readonly property bool loading: proc.running

    readonly property string objectPath: P.upowerObjectPath(nativePath)

    function refresh() {
        if (!active || !objectPath || proc.running || missingTool)
            return;
        proc.exited = false;
        proc.outputDone = false;
        proc.started = false;
        proc.reported = false;
        proc.command = ["gdbus", "call", "--system", "--dest", "org.freedesktop.UPower", "--object-path", objectPath, "--method", "org.freedesktop.UPower.Device.GetHistory", "rate", String(spanSeconds), String(resolution)];
        proc.running = true;
        watchdog.restart();
    }

    function _finish(ok, text) {
        watchdog.stop();
        fetchedAt = Date.now();
        failed = !ok;
        points = ok ? P.parseUPowerHistory(text) : [];
    }

    onActiveChanged: refresh()
    onSpanSecondsChanged: {
        points = [];
        refresh();
    }
    onObjectPathChanged: refresh()

    Timer {
        interval: 60000
        repeat: true
        running: root.active
        onTriggered: root.refresh()
    }

    // gdbus missing or UPower not answering.
    Timer {
        id: watchdog
        interval: 5000
        onTriggered: {
            proc.reported = true;
            proc.running = false;
            root._finish(false, "");
        }
    }

    // Reports once both the exit and the end of the output arrived, in either order.
    Process {
        id: proc

        property int exitCode: -1
        property bool exited: false
        property bool outputDone: false
        property bool started: false
        // Set once reported, so a command the watchdog stopped reports nothing more.
        property bool reported: true

        function report() {
            if (reported || !exited || !outputDone)
                return;
            reported = true;
            root._finish(exitCode === 0, output.text || "");
        }

        stdout: StdioCollector {
            id: output
            onStreamFinished: {
                proc.outputDone = true;
                proc.report();
            }
        }

        onStarted: started = true

        // A command that cannot start (gdbus not installed) stops running without starting
        // or exiting: report it at once, not after the watchdog.
        onRunningChanged: {
            if (running || started || reported)
                return;
            reported = true;
            root.missingTool = true;
            root._finish(false, "");
        }

        onExited: (code, status) => {
            exitCode = code;
            exited = true;
            report();
        }
    }
}
