import QtQuick
import Quickshell.Io
import "logic/Power.js" as P

// Reads one battery's sysfs files, without starting a process. FileView reads off the UI
// thread, so a slow embedded controller never blocks the shell. read() reloads the files and
// emits finished() once all of them have answered.
//
// The first read probes power_now. Batteries that have it are read from power_now and
// status only; the others from current_now, voltage_now and status.
//
// readDetails() reads temp and cycle_count apart, for the popout's details, and stops asking
// for those the driver lacks. For batteries read from power_now, it also reads voltage_now and
// current_now, which the regular reads skip.
QtObject {
    id: root

    // sysfs name, e.g. "BAT0", and its directory
    property string name: ""
    property string directory: ""

    // null: not probed yet
    property var hasPowerNow: null
    property bool _noTemp: false
    property bool _noCycles: false
    readonly property bool busy: _pending > 0

    signal finished(var files)
    signal detailsRead(var files)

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
            status: null
        };
        const views = [statusFile];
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

    property int _detailsPending: 0
    property int _detailsStalled: 0
    property var _details: ({})

    function readDetails() {
        if (!directory)
            return;
        // As for read(): a lost answer must not stop these for good.
        if (_detailsPending > 0 && ++_detailsStalled < 3)
            return;
        _detailsStalled = 0;
        _details = {
            temp: null,
            cycleCount: null,
            voltageNow: null,
            currentNow: null
        };
        const views = [];
        if (!_noTemp)
            views.push(tempFile);
        if (!_noCycles)
            views.push(cycleFile);
        if (hasPowerNow === true)
            views.push(detailVoltageFile, detailCurrentFile);
        if (views.length === 0) {
            detailsRead(_details);
            return;
        }
        _detailsPending = views.length;
        for (const view of views)
            view.reload();
    }

    function _answerDetail(key, text) {
        if (_detailsPending <= 0)
            return;
        _details[key] = text;
        if (--_detailsPending === 0)
            detailsRead(_details);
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

    // Apart from voltageFile and currentFile, so a details read never answers a regular one.
    readonly property FileView detailVoltageFile: FileView {
        path: root.directory ? `${root.directory}/voltage_now` : ""
        printErrors: false
        onLoaded: root._answerDetail("voltageNow", text())
        onLoadFailed: root._answerDetail("voltageNow", null)
    }

    readonly property FileView detailCurrentFile: FileView {
        path: root.directory ? `${root.directory}/current_now` : ""
        printErrors: false
        onLoaded: root._answerDetail("currentNow", text())
        onLoadFailed: root._answerDetail("currentNow", null)
    }

    readonly property FileView tempFile: FileView {
        path: root.directory ? `${root.directory}/temp` : ""
        printErrors: false
        onLoaded: root._answerDetail("temp", text())
        onLoadFailed: {
            root._noTemp = true;
            root._answerDetail("temp", null);
        }
    }

    readonly property FileView cycleFile: FileView {
        path: root.directory ? `${root.directory}/cycle_count` : ""
        printErrors: false
        onLoaded: root._answerDetail("cycleCount", text())
        onLoadFailed: {
            root._noCycles = true;
            root._answerDetail("cycleCount", null);
        }
    }
}
