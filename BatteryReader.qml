import QtQuick
import Quickshell.Io
import "logic/Power.js" as P

// Reads one battery's sysfs files, without starting a process. FileView reads off the UI
// thread, so a slow embedded controller never blocks the shell. read() reloads the files and
// emits finished() once all of them have answered.
//
// The first read probes power_now. Batteries that have it are read from power_now and
// status only; the others from current_now, voltage_now and status. While the panel is open
// (details), it also reads temp and cycle_count, and stops asking for those the driver lacks.
QtObject {
    id: root

    // sysfs name, e.g. "BAT0", and its directory
    property string name: ""
    property string directory: ""

    property bool details: false

    // null: not probed yet
    property var hasPowerNow: null
    property bool _noTemp: false
    property bool _noCycles: false
    readonly property bool busy: _pending > 0

    signal finished(var files)

    property int _pending: 0
    property int _stalled: 0
    property var _files: ({})

    function read() {
        if (!directory)
            return;
        // A read that never finished (a FileView that lost its signal) must not stop the
        // readings forever: start over after a few missed rounds.
        if (_pending > 0 && ++_stalled < 3)
            return;
        _stalled = 0;
        _files = {
            powerNow: null,
            currentNow: null,
            voltageNow: null,
            status: null,
            temp: null,
            cycleCount: null
        };
        const views = [statusFile];
        if (details && !_noTemp)
            views.push(tempFile);
        if (details && !_noCycles)
            views.push(cycleFile);
        if (hasPowerNow !== false)
            views.push(powerFile);
        if (hasPowerNow !== true)
            views.push(currentFile, voltageFile);
        _pending = views.length;
        for (const view of views)
            view.reload();
    }

    function _answer(key, text) {
        if (_pending <= 0)
            return;
        _files[key] = text;
        // Probe on the first read, and again whenever power_now stops answering.
        if (key === "powerNow")
            hasPowerNow = hasPowerNow === null ? P.parseInteger(text) !== null : (P.parseInteger(text) !== null ? true : null);
        if (--_pending === 0)
            finished(_files);
    }

    onDirectoryChanged: {
        hasPowerNow = null;
        _noTemp = false;
        _noCycles = false;
    }

    readonly property FileView powerFile: FileView {
        path: root.directory ? `${root.directory}/power_now` : ""
        printErrors: false
        onLoaded: root._answer("powerNow", text())
        onLoadFailed: root._answer("powerNow", null)
    }

    readonly property FileView currentFile: FileView {
        path: root.directory ? `${root.directory}/current_now` : ""
        printErrors: false
        onLoaded: root._answer("currentNow", text())
        onLoadFailed: root._answer("currentNow", null)
    }

    readonly property FileView voltageFile: FileView {
        path: root.directory ? `${root.directory}/voltage_now` : ""
        printErrors: false
        onLoaded: root._answer("voltageNow", text())
        onLoadFailed: root._answer("voltageNow", null)
    }

    readonly property FileView statusFile: FileView {
        path: root.directory ? `${root.directory}/status` : ""
        printErrors: false
        onLoaded: root._answer("status", text())
        onLoadFailed: root._answer("status", null)
    }

    readonly property FileView tempFile: FileView {
        path: root.directory ? `${root.directory}/temp` : ""
        printErrors: false
        onLoaded: root._answer("temp", text())
        onLoadFailed: {
            root._noTemp = true;
            root._answer("temp", null);
        }
    }

    readonly property FileView cycleFile: FileView {
        path: root.directory ? `${root.directory}/cycle_count` : ""
        printErrors: false
        onLoaded: root._answer("cycleCount", text())
        onLoadFailed: {
            root._noCycles = true;
            root._answer("cycleCount", null);
        }
    }
}
