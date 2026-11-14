import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Common
import qs.Modules.Plugins
import qs.Services
import "logic/Power.js" as P

// Single owner of the power readings. DMS creates it once per shell; the bar pills (one per
// bar and screen), their popouts and the settings page bind to it through
// PluginService.pluginDaemonInstances.
//
// It reads only while someone looks: a pill on a visible bar, an open popout or the settings
// page. Each view calls setConsumer(key, true) while it shows readings. Batteries come from
// UPower, which DMS already watches; their power is read from sysfs (see BatteryReader.qml),
// because UPower refreshes its rate only every 30 seconds or so and, for batteries that
// report a current but no power, multiplies by the design voltage instead of the live one.
// Batteries whose sysfs files cannot be read fall back to UPower's rate.
PluginComponent {
    id: root

    property var popoutService: null

    // ---- Settings (see PowerSettings.qml) -----------------------------------------

    readonly property int intervalSeconds: P.normalizeInterval(pluginData.refreshInterval)
    readonly property int averageCount: P.normalizeAverage(pluginData.averageReadings)
    // "auto" (DMS_PREFERRED_BATTERY, otherwise all laptop batteries) or a UPower native path
    readonly property string batteryChoice: pluginData.battery || "auto"

    // ---- Batteries ----------------------------------------------------------------

    readonly property var devices: {
        const all = BatteryService.batteries.filter(d => d.isPresent);
        const chosen = all.filter(d => d.nativePath === batteryChoice);
        if (chosen.length > 0)
            return chosen;
        if (BatteryService.usePreferred && BatteryService.preferredDevice)
            return [BatteryService.preferredDevice];
        return all;
    }
    // A string, so the readers are only recreated when the set of batteries changes.
    readonly property string readerKey: devices.map(d => d.nativePath).filter(name => P.supplyDirectory(name) !== "").join("\n")

    // ---- State ------------------------------------------------------------------------

    property var sample: P.unavailableSample()
    // One P.BatteryReading per battery read from sysfs; empty with UPower's rate.
    property var readings: []
    property var history: []
    // "sysfs", "upower" or "" before the first reading
    property string source: ""
    property real updatedAt: 0

    // The bar shows the mean of the last readings when averaging is on.
    readonly property real displayWatts: {
        if (!sample.available || sample.watts === null)
            return NaN;
        if (averageCount <= 1)
            return sample.watts;
        return P.averageOfLast(history, averageCount) ?? sample.watts;
    }
    readonly property var stats: P.recentStats(history, updatedAt)
    // Longer than this between two readings, the readings paused: charts leave a hole.
    readonly property real maxGapMs: Math.max(15, intervalSeconds * 3) * 1000

    // ---- Charger ------------------------------------------------------------------------

    // UPower can miss the charger being unplugged (the kernel sent no event) and then says
    // plugged in until the next plug. When it says plugged in while the battery discharges,
    // which a charge limit also does, the chargers' online files settle it. Otherwise
    // nothing more is read.
    readonly property bool checkCharger: BatteryService.isPluggedIn && sample.direction === "discharging"
    readonly property string chargerKey: UPower.devices.values.filter(d => d.type === UPowerDeviceType.LinePower).map(d => P.supplyDirectory(d.nativePath)).filter(dir => dir !== "").join("\n")
    // online by charger directory, as read
    property var _chargerOnline: ({})
    // true or false once read, null when unknown
    readonly property var chargerOnline: {
        const values = Object.keys(_chargerOnline).map(dir => _chargerOnline[dir]);
        return values.length === 0 ? null : values.some(online => online);
    }
    readonly property bool pluggedIn: BatteryService.isPluggedIn && !(checkCharger && chargerOnline === false)

    function refreshChargers() {
        for (let i = 0; i < chargers.count; i++)
            chargers.objectAt(i).reload();
    }

    onCheckChargerChanged: {
        if (!checkCharger)
            return;
        _chargerOnline = {};
        refreshChargers();
    }

    onPluggedInChanged: {
        if (!pluggedIn && BatteryService.isPluggedIn)
            console.warn("batteryPower: UPower says plugged in, but no charger is online in sysfs: showing the laptop as unplugged");
    }

    Instantiator {
        id: chargers
        model: root.chargerKey ? root.chargerKey.split("\n") : []

        delegate: FileView {
            required property string modelData
            path: `${modelData}/online`
            printErrors: false
            onLoaded: {
                const next = Object.assign({}, root._chargerOnline);
                next[modelData] = P.parseInteger(text()) === 1;
                root._chargerOnline = next;
            }
        }
    }

    readonly property bool polling: consumerCount > 0
    property int consumerCount: 0
    property var _consumers: ({})
    // An open popout showing its details also wants each battery's temperature and cycle
    // count. They are kept once read, so the popout shows them at once the next time.
    readonly property bool wantsDetails: Object.keys(_detailConsumers).length > 0
    property var _detailConsumers: ({})
    // P.BatteryDetails by sysfs name
    property var details: ({})
    property var _round: ({})
    property string _loggedSource: ""

    // ---- Public API -----------------------------------------------------------------

    function setConsumer(key, active) {
        if (!key || Boolean(_consumers[key]) === Boolean(active))
            return;
        const next = Object.assign({}, _consumers);
        if (active)
            next[key] = true;
        else
            delete next[key];
        _consumers = next;
        consumerCount = Object.keys(next).length;
    }

    function setDetails(key, active) {
        if (!key || Boolean(_detailConsumers[key]) === Boolean(active))
            return;
        const next = Object.assign({}, _detailConsumers);
        if (active)
            next[key] = true;
        else
            delete next[key];
        _detailConsumers = next;
    }

    onWantsDetailsChanged: {
        if (wantsDetails)
            refreshDetails();
    }

    function refreshDetails() {
        for (let i = 0; i < readers.count; i++)
            readers.objectAt(i).readDetails();
    }

    function refresh() {
        if (readers.count === 0) {
            _publish(_rateSample(), [], "upower");
            return;
        }
        _round = {};
        for (let i = 0; i < readers.count; i++)
            readers.objectAt(i).read();
    }

    function statusJson() {
        return JSON.stringify({
            polling: polling,
            intervalSeconds: intervalSeconds,
            source: source,
            pluggedIn: pluggedIn,
            updatedAt: updatedAt > 0 ? new Date(updatedAt).toISOString() : null,
            available: sample.available,
            direction: sample.direction,
            watts: sample.watts,
            signedWatts: sample.signedWatts,
            displayWatts: isFinite(displayWatts) ? displayWatts : null,
            volts: sample.volts,
            amps: sample.amps,
            batteries: readings,
            details: details
        }, null, 2);
    }

    // ---- Reading ------------------------------------------------------------------------

    function _rateSample() {
        return P.sampleFromRate(BatteryService.signedChangeRate, BatteryService.batteryAvailable, BatteryService.isPluggedIn);
    }

    function _collect(name, files) {
        const round = Object.assign({}, _round);
        round[name] = files;
        _round = round;
        const names = readerKey.split("\n");
        if (!names.every(n => n in round))
            return;
        const batteries = names.map(n => P.readBattery(n, round[n], BatteryService.isPluggedIn));
        const fromSysfs = P.combine(batteries);
        if (fromSysfs.available)
            _publish(fromSysfs, batteries, "sysfs");
        else
            _publish(_rateSample(), batteries, "upower");
    }

    function _publish(next, batteries, from) {
        const now = Date.now();
        sample = next;
        readings = batteries;
        source = from;
        history = P.appendHistory(history, next, now);
        updatedAt = now;
        if (from !== _loggedSource) {
            _loggedSource = from;
            if (from === "upower")
                console.warn(`batteryPower: cannot read ${readerKey.replace(/\n/g, ", ") || "any battery"} from sysfs, using UPower's charge rate`);
            else
                console.info(`batteryPower: reading ${batteries.map(b => `${b.name} (${b.method === "power" ? "power_now" : "current_now × voltage_now"})`).join(", ")}`);
        }
    }

    Instantiator {
        id: readers
        model: root.readerKey ? root.readerKey.split("\n") : []

        delegate: BatteryReader {
            required property string modelData
            name: modelData
            directory: P.supplyDirectory(modelData)
            onFinished: files => root._collect(name, files)
            onDetailsRead: files => {
                const next = Object.assign({}, root.details);
                next[name] = P.readDetails(files);
                root.details = next;
            }
        }
    }

    Timer {
        id: pollTimer
        interval: root.intervalSeconds * 1000
        running: root.polling
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.refresh();
            if (root.wantsDetails)
                root.refreshDetails();
            if (root.checkCharger)
                root.refreshChargers();
        }
    }

    // Plugging or unplugging: read again once the driver has updated, not at the next tick.
    Timer {
        id: plugTimer
        interval: 1500
        onTriggered: {
            if (root.polling)
                root.refresh();
        }
    }

    Connections {
        target: BatteryService
        function onIsPluggedInChanged() {
            plugTimer.restart();
        }
    }

    onReaderKeyChanged: {
        _round = {};
        if (polling)
            Qt.callLater(refresh);
    }

    IpcHandler {
        target: "batteryPower"

        function status(): string {
            return root.statusJson();
        }

        function watts(): string {
            return isFinite(root.displayWatts) ? root.displayWatts.toFixed(2) : "";
        }

        function refresh(): string {
            root.refresh();
            return "reading";
        }
    }
}
