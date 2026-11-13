import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Services
import "logic/Power.js" as P

// The popout's content. Laid out like DMS's battery popout: a hero card with the battery
// ring, then the recent power as a chart, statistics as grouped tiles, and the power
// profile. State lives in the daemon; this only renders it.
Column {
    id: root

    property var daemon: null
    property bool active: false
    property bool showChart: true
    property var openSettings: null
    property var openBattery: null
    property var openProcesses: null

    readonly property PowerTexts texts: PowerTexts {}
    readonly property var sample: daemon ? daemon.sample : P.unavailableSample()
    readonly property real shownWatts: daemon ? daemon.displayWatts : NaN
    readonly property var stats: daemon ? daemon.stats : null
    readonly property real now: daemon ? daemon.updatedAt : 0
    readonly property bool charging: sample.direction === "charging"
    readonly property bool levelLow: BatteryService.isLowBattery && !BatteryService.isCharging
    readonly property color accent: charging ? Theme.tertiary : Theme.primary

    readonly property string batteryLine: {
        if (!BatteryService.batteryAvailable)
            return "";
        const parts = [`${BatteryService.displayBatteryLevelText}%`, BatteryService.batteryStatus];
        const time = BatteryService.formatTimeRemaining();
        if (time !== "Unknown")
            parts.push(time);
        return parts.join(" · ");
    }

    readonly property var tiles: {
        const values = [];
        if (stats && stats.count >= 2) {
            values.push({
                label: I18n.trFor("batteryPowerUsage", "Average"),
                value: texts.watts(stats.average),
                icon: "equalizer"
            });
            values.push({
                label: I18n.trFor("batteryPowerUsage", "Peak"),
                value: texts.watts(stats.peak),
                icon: "arrow_upward"
            });
        }
        if (sample.volts !== null)
            values.push({
                label: I18n.trFor("batteryPowerUsage", "Voltage"),
                value: texts.number(sample.volts, 2, "V"),
                icon: "electric_meter"
            });
        if (sample.amps !== null && sample.direction !== "idle")
            values.push({
                label: I18n.trFor("batteryPowerUsage", "Current"),
                value: texts.number(sample.amps, 2, "A"),
                icon: "electrical_services"
            });
        return values;
    }

    spacing: PopoutMetrics.contentGap

    // ---- Hero -------------------------------------------------------------------------

    DCard {
        width: parent.width
        height: heroRow.implicitHeight + pad * 2
        restRadius: Theme.cornerRadiusL

        Row {
            id: heroRow
            width: parent.width
            spacing: Theme.spacingM

            DRingGauge {
                id: heroGauge
                width: Theme.iconButtonSize + Theme.spacingM
                height: width
                anchors.verticalCenter: parent.verticalCenter
                value: BatteryService.hasBatteryReading ? BatteryService.displayBatteryLevel / 100 : -1
                trackGap: Theme.spacingXXS
                ringColor: root.levelLow ? Theme.error : Theme.primary
                animated: root.active

                DIcon {
                    anchors.centerIn: parent
                    name: root.sample.direction === "idle" ? "power" : "bolt"
                    filled: root.charging
                    size: Theme.iconSize
                    color: root.levelLow ? Theme.error : Theme.primary
                }
            }

            Column {
                width: parent.width - heroGauge.width - settingsButton.width - parent.spacing * 2
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.spacingXXS

                StyledText {
                    width: parent.width
                    text: root.texts.heroTitle(root.sample, root.shownWatts)
                    font.pixelSize: Theme.fontSizeXXLarge
                    color: root.sample.available ? Theme.onSurface : Theme.onSurfaceVariant
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    text: root.texts.directionLabel(root.sample)
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                    color: root.accent
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    width: parent.width
                    visible: text !== ""
                    text: root.batteryLine
                    font.pixelSize: Theme.fontSizeSmall
                    color: root.levelLow ? Theme.error : Theme.onSurfaceVariant
                    wrapMode: Text.WordWrap
                }
            }

            DActionButton {
                id: settingsButton
                anchors.verticalCenter: parent.verticalCenter
                visible: typeof root.openSettings === "function"
                iconName: "settings"
                tooltipText: I18n.trFor("batteryPowerUsage", "Plugin settings")
                Accessible.name: tooltipText
                onClicked: root.openSettings()
            }
        }
    }

    // ---- Chart ------------------------------------------------------------------------

    DCard {
        width: parent.width
        height: chartColumn.implicitHeight + pad * 2
        restRadius: Theme.cornerRadiusL
        visible: root.showChart && root.stats !== null && root.stats.count >= 2

        Column {
            id: chartColumn
            width: parent.width
            spacing: Theme.spacingS

            StyledText {
                width: parent.width
                text: root.texts.chartTitle(root.stats)
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Theme.fontWeightMedium
                color: Theme.primary
                elide: Text.ElideRight
            }

            DSparkline {
                width: parent.width
                height: Theme.iconButtonSize * 2
                values: root.stats ? root.stats.values : []
                xValues: root.stats ? root.stats.times : []
                // From the first point shown, so a short history still spans the card.
                minimumX: root.stats ? root.stats.since : 0
                maximumX: root.now
                lineColor: root.accent
            }
        }
    }

    // ---- Statistics (grouped tiles) -----------------------------------------------------

    Row {
        id: tilesRow
        width: parent.width
        spacing: Theme.groupedListGap
        visible: root.tiles.length > 0

        Repeater {
            model: root.tiles

            StatTile {
                required property var modelData
                required property int index
                width: (tilesRow.width - tilesRow.spacing * (root.tiles.length - 1)) / root.tiles.length
                label: modelData.label
                value: modelData.value
                iconName: modelData.icon
                first: index === 0
                last: index === root.tiles.length - 1
            }
        }
    }

    // ---- Batteries, when there are several ------------------------------------------------

    DCard {
        width: parent.width
        height: batteryColumn.implicitHeight + pad * 2
        restRadius: Theme.cornerRadiusL
        visible: root.daemon !== null && root.daemon.readings.length > 1

        Column {
            id: batteryColumn
            width: parent.width
            spacing: Theme.spacingS

            Repeater {
                model: root.daemon ? root.daemon.readings : []

                Row {
                    id: batteryRow
                    required property var modelData
                    width: batteryColumn.width
                    spacing: Theme.spacingS

                    StyledText {
                        width: parent.width - batteryWatts.width - parent.spacing
                        text: batteryRow.modelData.name
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.onSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        id: batteryWatts
                        text: batteryRow.modelData.watts === null ? "–" : root.texts.watts(batteryRow.modelData.watts)
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Theme.fontWeightMedium
                        color: Theme.onSurface
                    }
                }
            }
        }
    }

    // ---- Power profile, as in DMS's battery popout -------------------------------------------

    DCard {
        width: parent.width
        height: profileColumn.implicitHeight + pad * 2
        restRadius: Theme.cornerRadiusL
        visible: PowerProfileWatcher.available

        Column {
            id: profileColumn
            width: parent.width
            spacing: Theme.spacingS

            StyledText {
                width: parent.width
                text: I18n.trFor("batteryPowerUsage", "Power profile")
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Theme.fontWeightMedium
                color: Theme.primary
            }

            DButtonGroup {
                readonly property var profiles: PowerProfileWatcher.availableProfiles

                width: parent.width
                fillWidth: true
                iconOnly: true
                checkEnabled: false
                model: profiles.map(profile => ({
                            text: Theme.getPowerProfileLabel(profile),
                            icon: ["eco", "speed", "bolt"][profile]
                        }))
                currentIndex: profiles.indexOf(PowerProfileWatcher.currentProfile)
                onSelectionChanged: (index, selected) => {
                    if (selected && !PowerProfileWatcher.applyProfile(profiles[index]))
                        ToastService.showError(I18n.trFor("batteryPowerUsage", "Failed to set power profile"));
                }
            }
        }
    }

    // ---- Notes and links -----------------------------------------------------------------

    StyledText {
        width: parent.width
        visible: root.charging || (root.daemon !== null && root.daemon.source === "upower")
        text: root.charging ? I18n.trFor("batteryPowerUsage", "While charging, this is the power stored in the battery, not what the laptop uses.") : root.texts.sourceDescription(root.daemon)
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.onSurfaceVariant
        wrapMode: Text.WordWrap
        leftPadding: Theme.spacingS
        rightPadding: Theme.spacingS
    }

    Row {
        anchors.right: parent.right
        spacing: Theme.spacingS
        visible: typeof root.openBattery === "function"

        DButton {
            text: I18n.trFor("batteryPowerUsage", "Processes")
            iconName: "list_alt"
            variant: "tonal"
            onClicked: root.openProcesses()
        }

        DButton {
            text: I18n.trFor("batteryPowerUsage", "Battery")
            iconName: "battery_full"
            variant: "tonal"
            onClicked: root.openBattery()
        }
    }

    // A tile of a grouped row: large outer corners, small inner ones, as in DMS.
    component StatTile: DCard {
        id: tile

        property string label: ""
        property string value: ""
        property string iconName: ""
        property bool first: false
        property bool last: false
        readonly property real startRadius: first ? Theme.cornerRadiusL : Theme.groupedListInnerRadius
        readonly property real endRadius: last ? Theme.cornerRadiusL : Theme.groupedListInnerRadius

        height: tileColumn.implicitHeight + pad * 2
        restRadius: Theme.groupedListInnerRadius
        topLeftRadius: I18n.isRtl ? endRadius : startRadius
        bottomLeftRadius: topLeftRadius
        topRightRadius: I18n.isRtl ? startRadius : endRadius
        bottomRightRadius: topRightRadius

        Column {
            id: tileColumn
            width: parent.width
            spacing: Theme.spacingXS

            DIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: tile.iconName
                size: Theme.iconSize
                color: Theme.primary
            }

            StyledText {
                width: parent.width
                text: tile.value
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Theme.fontWeightMedium
                color: Theme.onSurface
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }

            StyledText {
                width: parent.width
                text: tile.label
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.onSurfaceVariant
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }
        }
    }
}
