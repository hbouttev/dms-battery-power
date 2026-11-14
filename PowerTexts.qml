import QtQuick
import qs.Common
import qs.Services
import "logic/Power.js" as P

// The plugin's wording, in one place. Strings go through I18n.trFor with the plugin id
// written out, so DMS's extraction tooling finds them.
QtObject {
    id: root

    readonly property string decimalPoint: I18n.locale()?.decimalPoint || "."

    // "8.4 W", for the popout and the settings page
    function watts(value, decimals) {
        if (!isFinite(value))
            return "–";
        return P.formatWatts(value, {
            decimals: decimals ?? "auto",
            decimalPoint: decimalPoint,
            space: true
        });
    }

    function number(value, digits, unit) {
        return `${value.toFixed(digits).replace(".", decimalPoint)} ${unit}`;
    }

    function heroTitle(sample, shownWatts) {
        if (!sample.available)
            return I18n.trFor("batteryPower", "No reading");
        if (sample.direction === "idle")
            return I18n.trFor("batteryPower", "Plugged in");
        return watts(shownWatts);
    }

    // What the number means, for the popout and the settings page.
    function directionLabel(sample, pluggedIn) {
        switch (sample.direction) {
        case "discharging":
            // Above a charge limit, the laptop runs on its battery although plugged in.
            return pluggedIn ? I18n.trFor("batteryPower", "Drawn from the battery, though plugged in") : I18n.trFor("batteryPower", "Drawn from the battery");
        case "charging":
            return I18n.trFor("batteryPower", "Going into the battery");
        case "idle":
            return I18n.trFor("batteryPower", "No power through the battery");
        }
        return I18n.trFor("batteryPower", "The battery's power cannot be read");
    }

    // The chart starts at the last plug or unplug when the history has it, otherwise at the
    // first reading (the readings pause while no pill is visible).
    function chartTitle(stats) {
        if (!stats)
            return "";
        const time = new Date(stats.since).toLocaleTimeString(I18n.locale(), SettingsData.use24HourClock !== false ? "HH:mm" : "h:mm AP");
        if (stats.switched)
            return stats.direction === "charging" ? I18n.trFor("batteryPower", "Charging since %1").arg(time) : I18n.trFor("batteryPower", "On battery since %1").arg(time);
        if (stats.times[stats.times.length - 1] - stats.since >= P.HISTORY_WINDOW_MS - 60 * 1000)
            return I18n.trFor("batteryPower", "Last 10 minutes");
        return I18n.trFor("batteryPower", "Since %1").arg(time);
    }

    // A reading's state in the history chart's readout.
    function historyState(direction) {
        switch (direction) {
        case "charging":
            return I18n.trFor("batteryPower", "Charging");
        case "discharging":
            return I18n.trFor("batteryPower", "On battery");
        }
        return I18n.trFor("batteryPower", "Plugged in");
    }

    function sourceDescription(daemon) {
        if (!daemon || daemon.source === "")
            return I18n.trFor("batteryPower", "Waiting for the first reading");
        if (daemon.source === "upower")
            return I18n.trFor("batteryPower", "From UPower's charge rate, which updates about every 30 seconds: the battery's sysfs files cannot be read.");
        const parts = daemon.readings.map(r => r.method === "power" ? I18n.trFor("batteryPower", "%1: power_now").arg(r.name) : I18n.trFor("batteryPower", "%1: current_now × voltage_now").arg(r.name));
        return I18n.trFor("batteryPower", "Read every %1 s from sysfs (%2)").arg(daemon.intervalSeconds).arg(parts.join(", "));
    }

    readonly property var clickOptions: [
        {
            label: I18n.trFor("batteryPower", "Open the power panel"),
            value: "panel"
        },
        {
            label: I18n.trFor("batteryPower", "Open DMS's battery popout"),
            value: "battery"
        },
        {
            label: I18n.trFor("batteryPower", "Switch the power profile"),
            value: "profile"
        },
        {
            label: I18n.trFor("batteryPower", "Open the process list"),
            value: "processes"
        },
        {
            label: I18n.trFor("batteryPower", "Open these settings"),
            value: "settings"
        },
        {
            label: I18n.trFor("batteryPower", "Do nothing"),
            value: "none"
        }
    ]
}
