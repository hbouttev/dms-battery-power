import QtQuick
import Quickshell.Io
import "logic/Power.js" as P

// A battery's rate history, as UPower records it: about every 30 seconds, from the design
// voltage, over days. Read with gdbus, since UPower answers GetHistory without root and
// plugins have no D-Bus API of their own. Once active: the whole span, then, while live, the
// last minutes every minute, added to it.
Item {
    id: root

    property string nativePath: ""
    // A week, as DMS's battery history.
    property int spanSeconds: 604800
    property bool active: false
    // Kept up to date while shown.
    property bool live: false

    // UPower averages the points down to the number asked: one per 30 seconds keeps its own.
    readonly property int pointSeconds: 30
    readonly property int recentSeconds: 900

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
        const seconds = points.length > 0 ? recentSeconds : spanSeconds;
        proc.recent = points.length > 0;
        proc.path = objectPath;
        proc.exited = false;
        proc.outputDone = false;
        proc.started = false;
        proc.reported = false;
        proc.command = ["gdbus", "call", "--system", "--dest", "org.freedesktop.UPower", "--object-path", objectPath, "--method", "org.freedesktop.UPower.Device.GetHistory", "rate", String(seconds), String(Math.round(seconds / pointSeconds))];
        proc.running = true;
        watchdog.restart();
    }

    function _finish(ok, text) {
        watchdog.stop();
        // Fetched for the battery shown before: ask again for this one.
        if (proc.path !== objectPath) {
            Qt.callLater(refresh);
            return;
        }
        fetchedAt = Date.now();
        // A failed recent fetch keeps what is loaded.
        failed = !ok && points.length === 0;
        if (!ok)
            return;
        const fetched = P.parseUPowerHistory(text);
        points = proc.recent ? P.mergeHistory(points, fetched, fetchedAt - spanSeconds * 1000) : fetched;
    }

    onActiveChanged: refresh()
    onObjectPathChanged: {
        points = [];
        failed = false;
        fetchedAt = 0;
        refresh();
    }

    // Also on start, to catch up when shown after a while.
    Timer {
        interval: 60000
        repeat: true
        triggeredOnStart: true
        running: root.active && root.live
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
        property bool recent: false
        property string path: ""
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
