import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins
import qs.Services
import "logic/Power.js" as P

PluginSettings {
    id: root
    pluginId: "batteryPower"

    readonly property var daemon: PluginService.pluginDaemonInstances?.[pluginId] ?? null
    readonly property PowerTexts texts: PowerTexts {}
    readonly property string consumerKey: "settings"

    // The live reading below needs readings while the page is open.
    onDaemonChanged: daemon?.setConsumer(consumerKey, true)
    Component.onCompleted: daemon?.setConsumer(consumerKey, true)
    Component.onDestruction: daemon?.setConsumer(consumerKey, false)

    // ---- Live reading ---------------------------------------------------------------

    DCard {
        width: parent.width
        height: liveColumn.implicitHeight + pad * 2
        restRadius: Theme.cornerRadiusL

        Column {
            id: liveColumn
            width: parent.width
            spacing: Theme.spacingXXS

            StyledText {
                width: parent.width
                text: root.daemon ? root.texts.heroTitle(root.daemon.sample, root.daemon.displayWatts) : "–"
                font.pixelSize: Theme.fontSizeXLarge
                color: Theme.onSurface
            }

            StyledText {
                width: parent.width
                text: root.daemon ? root.texts.directionLabel(root.daemon.sample, BatteryService.isPluggedIn) : ""
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Theme.fontWeightMedium
                color: Theme.primary
                wrapMode: Text.Wrap
            }

            StyledText {
                width: parent.width
                text: root.texts.sourceDescription(root.daemon)
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.onSurfaceVariant
                wrapMode: Text.Wrap
            }
        }
    }

    // ---- History ------------------------------------------------------------------------

    // The last 10 minutes from the plugin's own readings, or the last hour or day from
    // UPower's history, which is less precise but goes back further.
    DCard {
        id: historyCard

        // 0: the last 10 minutes, 1: the last hour, 2: the last 24 hours
        property int range: 0
        readonly property bool fromUPower: range > 0
        readonly property real spanMs: [P.HISTORY_WINDOW_MS, 3600000, 86400000][range]
        readonly property real rangeEnd: {
            if (fromUPower)
                return upowerHistory.fetchedAt > 0 ? upowerHistory.fetchedAt : Date.now();
            return root.daemon && root.daemon.updatedAt > 0 ? root.daemon.updatedAt : Date.now();
        }
        readonly property real rangeStart: rangeEnd - spanMs
        readonly property var points: fromUPower ? upowerHistory.points : (root.daemon ? root.daemon.history : [])
        // The readings pause while nothing shows them, so the window can start late.
        readonly property bool partial: !fromUPower && (points.length === 0 || points[0].t > rangeStart + (root.daemon?.maxGapMs ?? 0))
        readonly property string timeFormat: SettingsData.use24HourClock !== false ? "HH:mm" : "h:mm AP"

        width: parent.width
        height: historyColumn.implicitHeight + pad * 2
        restRadius: Theme.cornerRadiusL

        Column {
            id: historyColumn
            width: parent.width
            spacing: Theme.spacingS

            Item {
                width: parent.width
                height: rangeGroup.height

                StyledText {
                    anchors.left: parent.left
                    anchors.right: rangeGroup.left
                    anchors.rightMargin: Theme.spacingS
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.trFor("batteryPower", "History")
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                    color: Theme.primary
                    elide: Text.ElideRight
                }

                DButtonGroup {
                    id: rangeGroup
                    anchors.right: parent.right
                    size: "small"
                    checkEnabled: false
                    model: [
                        {
                            text: I18n.trFor("batteryPower", "10 min")
                        },
                        {
                            text: I18n.trFor("batteryPower", "1 h")
                        },
                        {
                            text: I18n.trFor("batteryPower", "24 h")
                        }
                    ]
                    currentIndex: historyCard.range
                    onSelectionChanged: (index, selected) => {
                        if (selected)
                            historyCard.range = index;
                    }
                }
            }

            // The point under the pointer, otherwise what the chart covers.
            StyledText {
                width: parent.width
                text: {
                    const point = historyChart.hoverPoint;
                    if (point) {
                        const date = new Date(point.t);
                        let time = date.toLocaleTimeString(I18n.locale(), historyCard.fromUPower ? historyCard.timeFormat : historyCard.timeFormat.replace("mm", "mm:ss"));
                        if (historyCard.range === 2)
                            time = `${date.toLocaleDateString(I18n.locale(), "MMM d")} ${time}`;
                        return `${time} · ${root.texts.watts(point.watts)} · ${root.texts.historyState(point.direction)}`;
                    }
                    if (historyCard.fromUPower) {
                        if (upowerHistory.missingTool)
                            return I18n.trFor("batteryPower", "UPower's history needs gdbus, which comes with GLib");
                        if (upowerHistory.failed)
                            return I18n.trFor("batteryPower", "UPower's history is not available");
                        if (historyCard.points.length === 0)
                            return upowerHistory.loading ? I18n.trFor("batteryPower", "Loading…") : I18n.trFor("batteryPower", "No history yet");
                        return historyCard.range === 1 ? I18n.trFor("batteryPower", "Last hour") : I18n.trFor("batteryPower", "Last 24 hours");
                    }
                    if (!historyCard.partial)
                        return I18n.trFor("batteryPower", "Last 10 minutes");
                    if (historyCard.points.length === 0)
                        return I18n.trFor("batteryPower", "No readings yet");
                    return I18n.trFor("batteryPower", "Readings since %1").arg(new Date(historyCard.points[0].t).toLocaleTimeString(I18n.locale(), historyCard.timeFormat));
                }
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.onSurfaceVariant
                elide: Text.ElideRight
            }

            PowerChart {
                id: historyChart
                visible: historyCard.points.length > 0
                width: parent.width
                height: Theme.iconButtonSize * 4
                points: historyCard.points
                rangeStart: historyCard.rangeStart
                rangeEnd: historyCard.rangeEnd
                // UPower records a point when the rate changes, at least every few minutes
                // while it runs: longer is a suspend or a shutdown.
                maxGapMs: historyCard.fromUPower ? 15 * 60000 : (root.daemon ? root.daemon.maxGapMs : 60000)
                timeAxis: true
                hoverable: true
            }

            StyledText {
                width: parent.width
                visible: historyCard.fromUPower
                text: I18n.trFor("batteryPower", "From UPower's history, which records the rate about every 30 seconds from the battery's design voltage: less precise than the last 10 minutes.")
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.onSurfaceVariant
                wrapMode: Text.Wrap
            }

            StyledText {
                width: parent.width
                visible: historyCard.partial
                text: I18n.trFor("batteryPower", "The plugin reads only while a pill is on a visible bar, its panel is open, or this page is open, so the chart can start late or have holes.")
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.onSurfaceVariant
                wrapMode: Text.Wrap
            }
        }
    }

    UPowerHistory {
        id: upowerHistory
        // Not drawn: hidden, so the page's column leaves no gap for it.
        visible: false
        // The battery the plugin reads; the first one when it adds several up.
        nativePath: root.daemon?.devices?.[0]?.nativePath ?? ""
        spanSeconds: historyCard.range === 2 ? 86400 : 3600
        resolution: historyCard.range === 2 ? 480 : 240
        active: historyCard.fromUPower
    }

    // ---- Reading --------------------------------------------------------------------

    SectionHeader {
        text: I18n.trFor("batteryPower", "Reading")
    }

    SliderSetting {
        settingKey: "refreshInterval"
        label: I18n.trFor("batteryPower", "Read every")
        description: I18n.trFor("batteryPower", "Only while a pill is on a visible bar, its panel is open, or this page is open.")
        defaultValue: P.DEFAULT_INTERVAL_SECONDS
        minimum: P.MIN_INTERVAL_SECONDS
        maximum: P.MAX_INTERVAL_SECONDS
        unit: "s"
        startIcon: "schedule"
    }

    SelectionSetting {
        settingKey: "averageReadings"
        label: I18n.trFor("batteryPower", "Smoothing")
        description: I18n.trFor("batteryPower", "Show the average of the last readings in the bar. Plugging in or unplugging starts a new average.")
        options: P.AVERAGE_CHOICES.map(n => ({
                    label: n === 1 ? I18n.trFor("batteryPower", "Off") : I18n.trFor("batteryPower", "Last %1 readings").arg(n),
                    value: String(n)
                }))
        defaultValue: "1"
    }

    SelectionSetting {
        settingKey: "battery"
        label: I18n.trFor("batteryPower", "Battery")
        description: I18n.trFor("batteryPower", "Automatic uses DMS_PREFERRED_BATTERY when it is set, otherwise adds up all laptop batteries.")
        visible: BatteryService.batteries.length > 1
        options: [
            {
                label: I18n.trFor("batteryPower", "Automatic"),
                value: "auto"
            }
        ].concat(BatteryService.batteries.map(d => ({
                    label: d.model ? `${d.model} (${d.nativePath})` : d.nativePath,
                    value: d.nativePath
                })))
        defaultValue: "auto"
    }

    // ---- Power in the bar ---------------------------------------------------------------

    SectionHeader {
        text: I18n.trFor("batteryPower", "Power in the bar")
    }

    ToggleSetting {
        settingKey: "showPowerIcon"
        label: I18n.trFor("batteryPower", "Show the bolt icon")
        description: I18n.trFor("batteryPower", "Filled and in the accent color while charging. A plug shows instead when nothing flows and the battery is hidden.")
        defaultValue: true
    }

    SelectionSetting {
        settingKey: "decimals"
        label: I18n.trFor("batteryPower", "Decimals")
        description: I18n.trFor("batteryPower", "Automatic shows one decimal under 10 W and none above, like DMS's battery widget.")
        options: [
            {
                label: I18n.trFor("batteryPower", "Automatic"),
                value: "auto"
            },
            {
                label: I18n.trFor("batteryPower", "None"),
                value: "0"
            },
            {
                label: I18n.trFor("batteryPower", "One"),
                value: "1"
            },
            {
                label: I18n.trFor("batteryPower", "Two"),
                value: "2"
            }
        ]
        defaultValue: "auto"
    }

    SelectionSetting {
        settingKey: "signs"
        label: I18n.trFor("batteryPower", "Sign")
        options: [
            {
                label: I18n.trFor("batteryPower", "+ while charging"),
                value: "charging"
            },
            {
                label: I18n.trFor("batteryPower", "+ charging, − discharging"),
                value: "both"
            },
            {
                label: I18n.trFor("batteryPower", "None"),
                value: "none"
            }
        ]
        defaultValue: "charging"
    }

    SelectionSetting {
        settingKey: "whenCharging"
        label: I18n.trFor("batteryPower", "While charging")
        description: I18n.trFor("batteryPower", "The charge rate is the power going into the battery, not what the laptop uses. When plugged in without charging, nothing is shown.")
        options: [
            {
                label: I18n.trFor("batteryPower", "Show the charge rate"),
                value: "show"
            },
            {
                label: I18n.trFor("batteryPower", "Hide the power"),
                value: "hide"
            }
        ]
        defaultValue: "show"
    }

    ToggleSetting {
        settingKey: "stableWidth"
        label: I18n.trFor("batteryPower", "Fixed width")
        description: I18n.trFor("batteryPower", "Keep the room of two digits, so the pill does not change size between 0 and 99 W.")
        defaultValue: true
    }

    // ---- Battery in the bar -----------------------------------------------------------

    SectionHeader {
        text: I18n.trFor("batteryPower", "Battery in the bar")
    }

    StyledText {
        width: parent.width
        text: I18n.trFor("batteryPower", "Shows the battery like DMS's battery widget does, so this pill can replace it. Its colors follow the bar's battery color setting and the critical battery animation.")
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.Wrap
    }

    SelectionSetting {
        id: styleSetting
        settingKey: "batteryStyle"
        label: I18n.trFor("batteryPower", "Battery style")
        options: [
            {
                label: I18n.trFor("batteryPower", "Hidden"),
                value: "none"
            },
            {
                label: I18n.trFor("batteryPower", "Icon"),
                value: "icon"
            },
            {
                label: I18n.trFor("batteryPower", "Solid"),
                value: "solid"
            },
            {
                label: I18n.trFor("batteryPower", "Outline"),
                value: "outline"
            },
            {
                label: I18n.trFor("batteryPower", "Circle"),
                value: "ring"
            },
            {
                label: I18n.trFor("batteryPower", "Duo (with the network)"),
                value: "duo"
            }
        ]
        defaultValue: "none"
    }

    readonly property bool batteryShown: P.normalizeBatteryStyle(styleSetting.value) !== "none"

    ToggleSetting {
        id: percentSetting
        settingKey: "showPercent"
        label: I18n.trFor("batteryPower", "Show percentage")
        visible: root.batteryShown
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "percentOnlyOnBattery"
        label: I18n.trFor("batteryPower", "Percentage only on battery")
        visible: root.batteryShown && percentSetting.value
        defaultValue: false
    }

    ToggleSetting {
        id: timeSetting
        settingKey: "showTime"
        label: I18n.trFor("batteryPower", "Show remaining time")
        visible: root.batteryShown
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "timeOnlyOnBattery"
        label: I18n.trFor("batteryPower", "Remaining time only on battery")
        visible: root.batteryShown && timeSetting.value === true
        defaultValue: false
    }

    // ---- Power panel --------------------------------------------------------------------

    SectionHeader {
        text: I18n.trFor("batteryPower", "Power panel")
    }

    SelectionSetting {
        settingKey: "panelContent"
        label: I18n.trFor("batteryPower", "Content")
        description: I18n.trFor("batteryPower", "With the battery, the panel also shows what DMS's battery popout does: health, capacity, temperature, other devices' batteries and each battery.")
        options: [
            {
                label: I18n.trFor("batteryPower", "Power and battery"),
                value: "full"
            },
            {
                label: I18n.trFor("batteryPower", "Power only"),
                value: "power"
            }
        ]
        defaultValue: "full"
    }

    ToggleSetting {
        settingKey: "showChart"
        label: I18n.trFor("batteryPower", "Show the chart")
        description: I18n.trFor("batteryPower", "The power over the last 10 minutes, or since the last plug or unplug.")
        defaultValue: false
    }

    // ---- Clicks ---------------------------------------------------------------------------

    SectionHeader {
        text: I18n.trFor("batteryPower", "Clicks")
    }

    SelectionSetting {
        settingKey: "leftClick"
        label: I18n.trFor("batteryPower", "Click")
        options: root.texts.clickOptions
        defaultValue: "panel"
    }

    SelectionSetting {
        settingKey: "rightClick"
        label: I18n.trFor("batteryPower", "Right click")
        description: I18n.trFor("batteryPower", "Switching the power profile cycles through them, like a right click on DMS's battery widget.")
        options: root.texts.clickOptions
        defaultValue: "profile"
    }

    ToggleSetting {
        settingKey: "scrollBrightness"
        label: I18n.trFor("batteryPower", "Scroll to change brightness")
        description: I18n.trFor("batteryPower", "Like scrolling on DMS's battery widget.")
        defaultValue: false
    }

    // Same style as DMS's own settings section labels.
    component SectionHeader: StyledText {
        width: parent.width
        topPadding: Theme.spacingM
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Theme.fontWeightMedium
        color: Theme.primary
    }
}
