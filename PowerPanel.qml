import QtQuick
import Quickshell.Services.UPower
import qs.Common
import qs.DCommon.Widgets
import qs.Services
import "logic/Power.js" as P

// The popout's content. Laid out like DMS's battery popout: a hero card with the battery
// ring, then the recent power as a chart, statistics as grouped tiles, and the power
// profile. With withBattery, it also shows what DMS's battery popout does (health, capacity,
// temperature, other devices' batteries, each battery), so that popout is not needed.
// Readings few people need (voltage, current, temperature, cycles) sit in a collapsed
// Details section, which stays as the user leaves it. State lives in the daemon; this only
// renders it.
Column {
    id: root

    property var daemon: null
    property bool active: false
    property bool showChart: true
    property bool withBattery: true
    property bool detailsExpanded: false
    property var saveDetailsExpanded: null
    property var openSettings: null
    property var openBattery: null
    property var openBatterySettings: null
    property var openProcesses: null

    readonly property PowerTexts texts: PowerTexts {}
    readonly property var sample: daemon ? daemon.sample : P.unavailableSample()
    readonly property real shownWatts: daemon ? daemon.displayWatts : NaN
    readonly property var stats: daemon ? daemon.stats : null
    readonly property real now: daemon ? daemon.updatedAt : 0
    readonly property bool charging: sample.direction === "charging"
    readonly property bool plugIcon: P.usesPlugIcon(sample.direction, BatteryService.isPluggedIn)
    readonly property bool levelLow: BatteryService.isLowBattery && !BatteryService.isCharging
    readonly property color accent: charging ? Theme.tertiary : Theme.primary
    readonly property var readings: daemon ? daemon.readings : []
    // Temperature and cycles are a single battery's.
    readonly property var singleDetails: readings.length === 1 && daemon ? daemon.details[readings[0].name] ?? null : null
    readonly property bool multipleBatteries: !BatteryService.usePreferred && BatteryService.batteries.length > 1

    readonly property string batteryLine: {
        if (!BatteryService.batteryAvailable)
            return "";
        const parts = [`${BatteryService.displayBatteryLevelText}%`, BatteryService.batteryStatus];
        const time = P.showsTime(sample.direction, BatteryService.isCharging) ? BatteryService.formatTimeRemaining() : "Unknown";
        if (time !== "Unknown") {
            const until = BatteryService.formatEstimatedTime();
            parts.push(until ? `${time} (${until})` : time);
        }
        return parts.join(" · ");
    }

    // The recent power, then the battery's health and capacity as in DMS's battery popout
    // (without its power tile: the hero card has a better one).
    readonly property var mainTiles: {
        const values = [];
        if (stats && stats.count >= 2) {
            values.push(tileData(I18n.trFor("batteryPower", "Average"), texts.watts(stats.average), "equalizer"));
            values.push(tileData(I18n.trFor("batteryPower", "Peak"), texts.watts(stats.peak), "arrow_upward"));
        }
        if (!withBattery || !BatteryService.batteryAvailable)
            return values;
        const health = parseInt(BatteryService.batteryHealth);
        if (isFinite(health) && health > 0)
            values.push(tileData(I18n.trFor("batteryPower", "Health"), `${health}%`, "ecg_heart", health / 100, health < 80));
        if (BatteryService.batteryCapacity > 0)
            values.push(tileData(I18n.trFor("batteryPower", "Capacity"), texts.number(BatteryService.batteryCapacity, 1, "Wh"), "battery_full"));
        return values;
    }

    readonly property var detailTiles: {
        const values = [];
        // Batteries read from power_now get these from the details read only.
        const volts = sample.volts ?? singleDetails?.volts ?? null;
        const amps = sample.amps ?? singleDetails?.amps ?? null;
        if (volts !== null)
            values.push(tileData(I18n.trFor("batteryPower", "Voltage"), texts.number(volts, 2, "V"), "electric_meter"));
        if (amps !== null && sample.direction !== "idle")
            values.push(tileData(I18n.trFor("batteryPower", "Current"), texts.number(amps, 2, "A"), "electrical_services"));
        if (withBattery && singleDetails && singleDetails.celsius !== null)
            values.push(tileData(I18n.trFor("batteryPower", "Temperature"), `${Math.round(singleDetails.celsius)} °C`, "device_thermostat"));
        if (withBattery && singleDetails && singleDetails.cycles !== null)
            values.push(tileData(I18n.trFor("batteryPower", "Cycles"), String(singleDetails.cycles), "autorenew"));
        return values;
    }

    readonly property string degradation: {
        if (typeof PowerProfiles === "undefined")
            return "";
        switch (PowerProfiles.degradationReason) {
        case PerformanceDegradationReason.LapDetected:
            return I18n.trFor("batteryPower", "Performance is reduced: the laptop is on a lap.");
        case PerformanceDegradationReason.HighTemperature:
            return I18n.trFor("batteryPower", "Performance is reduced: the laptop is too hot.");
        }
        return "";
    }

    function tileData(label, value, icon, ratio, warning) {
        return {
            label,
            value,
            icon,
            ratio: ratio ?? -1,
            warning: warning === true
        };
    }

    function readingFor(nativePath) {
        return readings.find(r => r.name === nativePath) ?? null;
    }

    // As DMS's battery popout computes each battery's time left.
    function deviceTime(device) {
        let time = 0;
        if (device.state === UPowerDeviceState.Charging)
            time = device.timeToFull;
        else if (device.state === UPowerDeviceState.Discharging)
            time = device.timeToEmpty > 0 ? device.timeToEmpty : device.changeRate > 0 ? 3600 * device.energy / device.changeRate : 0;
        return isFinite(time) && time > 0 && time <= 86400 ? BatteryService.formatDuration(time) : "";
    }

    function deviceDetails(device) {
        const values = [];
        const reading = readingFor(device.nativePath);
        if (reading && reading.watts !== null)
            values.push({
                label: I18n.trFor("batteryPower", "Power"),
                value: texts.watts(reading.watts),
                color: Theme.onSurface
            });
        if (device.healthSupported && device.healthPercentage > 0)
            values.push({
                label: I18n.trFor("batteryPower", "Health"),
                value: `${Math.round(device.healthPercentage)}%`,
                color: device.healthPercentage < 80 ? Theme.error : Theme.onSurface
            });
        if (device.energyCapacity > 0)
            values.push({
                label: I18n.trFor("batteryPower", "Capacity"),
                value: texts.number(device.energyCapacity, 1, "Wh"),
                color: Theme.onSurface
            });
        const time = deviceTime(device);
        if (time)
            values.push({
                label: device.state === UPowerDeviceState.Charging ? I18n.trFor("batteryPower", "To full") : I18n.trFor("batteryPower", "Left"),
                value: time,
                color: Theme.onSurface
            });
        return values;
    }

    // While open with the battery: other devices' batteries, which BatteryService lists only
    // while referenced. While open with the details expanded: what the daemon reads only when
    // asked (temperature, cycles, and the voltage and current of power_now batteries).
    readonly property bool wantsDevices: active && withBattery
    readonly property bool wantsDetails: active && detailsButton.expanded
    readonly property string detailsKey: `panel-${Math.random().toString(36).slice(2)}`
    property bool _refHeld: false

    function _syncDetails() {
        daemon?.setDetails(detailsKey, wantsDetails);
        if (wantsDevices === _refHeld)
            return;
        _refHeld = wantsDevices;
        if (wantsDevices)
            BatteryService.addRef();
        else
            BatteryService.removeRef();
    }

    onWantsDevicesChanged: _syncDetails()
    onWantsDetailsChanged: _syncDetails()
    onDaemonChanged: _syncDetails()
    Component.onCompleted: _syncDetails()
    Component.onDestruction: {
        daemon?.setDetails(detailsKey, false);
        if (_refHeld)
            BatteryService.removeRef();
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
                    name: root.plugIcon ? "power" : "bolt"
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
                    text: root.texts.directionLabel(root.sample, BatteryService.isPluggedIn)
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
                tooltipText: I18n.trFor("batteryPower", "Plugin settings")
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

            // The power from 0 to a round scale, with lines and labels at the top, the half and
            // 0, laid out like DMS's battery history chart (Settings, Battery).
            Item {
                id: chartArea
                readonly property real scaleMax: P.chartScale(root.stats ? root.stats.peak : 0)
                // The top and half labels are the widest; 0 is always narrower.
                readonly property real axisWidth: Math.max(topMetrics.implicitWidth, halfMetrics.implicitWidth)

                function label(watts) {
                    const digits = Number.isInteger(watts) ? "0" : Number.isInteger(Math.round(watts * 1000) / 100) ? "1" : "2";
                    return root.texts.watts(watts, digits);
                }

                StyledText {
                    id: topMetrics
                    visible: false
                    font.pixelSize: Theme.fontSizeSmall
                    text: chartArea.label(chartArea.scaleMax)
                }

                StyledText {
                    id: halfMetrics
                    visible: false
                    font.pixelSize: Theme.fontSizeSmall
                    text: chartArea.label(chartArea.scaleMax / 2)
                }

                width: parent.width
                height: Theme.iconButtonSize * 2

                Repeater {
                    model: [1, 0.5, 0]

                    Item {
                        id: gridLine
                        required property real modelData
                        readonly property real lineY: sparkline.y + (1 - modelData) * sparkline.height

                        anchors.fill: parent

                        Rectangle {
                            width: sparkline.width
                            height: Theme.dividerWidth
                            y: gridLine.lineY - height / 2
                            color: Theme.outlineVariant
                        }

                        StyledText {
                            anchors.right: parent.right
                            y: Math.max(0, Math.min(parent.height - height, gridLine.lineY - height / 2))
                            text: chartArea.label(chartArea.scaleMax * gridLine.modelData)
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.onSurfaceVariant
                        }
                    }
                }

                DSparkline {
                    id: sparkline
                    // As DMS's battery history chart: lines inset a little, straight segments
                    // (a smoothed curve can rise above the real peak).
                    y: Theme.spacingXS
                    width: parent.width - chartArea.axisWidth - Theme.spacingS
                    height: parent.height - Theme.spacingXS * 2
                    insetTop: 0
                    insetBottom: 0
                    curved: false
                    values: root.stats ? root.stats.values : []
                    xValues: root.stats ? root.stats.times : []
                    // From the first point shown, so a short history still spans the card.
                    minimumX: root.stats ? root.stats.since : 0
                    maximumX: root.now
                    minimum: 0
                    maximum: chartArea.scaleMax
                    lineColor: root.accent
                }
            }
        }
    }

    // ---- Statistics (grouped tiles) -----------------------------------------------------

    TileRow {
        tiles: root.mainTiles
    }

    // Low emphasis: most people never need these. Saved, so it opens the same way next time.
    DButton {
        id: detailsButton
        property bool expanded: root.detailsExpanded
        anchors.right: parent.right
        visible: root.detailTiles.length > 0
        variant: "text"
        text: expanded ? I18n.trFor("batteryPower", "Hide details") : I18n.trFor("batteryPower", "Details")
        iconName: expanded ? "expand_less" : "expand_more"
        Accessible.name: text
        onClicked: {
            expanded = !expanded;
            if (typeof root.saveDetailsExpanded === "function")
                root.saveDetailsExpanded(expanded);
        }
    }

    TileRow {
        tiles: detailsButton.expanded ? root.detailTiles : []
    }

    // ---- Batteries, when there are several (without the battery details) -----------------

    DCard {
        width: parent.width
        height: batteryColumn.implicitHeight + pad * 2
        restRadius: Theme.cornerRadiusL
        visible: !root.withBattery && root.readings.length > 1

        Column {
            id: batteryColumn
            width: parent.width
            spacing: Theme.spacingS

            Repeater {
                model: root.withBattery ? [] : root.readings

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
                text: I18n.trFor("batteryPower", "Power profile")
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
                        ToastService.showError(I18n.trFor("batteryPower", "Failed to set power profile"));
                }
            }
        }
    }

    // power-profiles-daemon holding the performance profile back, as DMS's popout warns.
    DCard {
        width: parent.width
        height: degradationRow.implicitHeight + pad * 2
        restRadius: Theme.cornerRadiusL
        color: Theme.errorContainer
        visible: PowerProfileWatcher.available && root.degradation !== ""

        Row {
            id: degradationRow
            width: parent.width
            spacing: Theme.spacingM

            DIcon {
                id: degradationIcon
                anchors.verticalCenter: parent.verticalCenter
                name: "warning"
                size: Theme.iconSize
                color: Theme.onErrorContainer
            }

            StyledText {
                width: parent.width - degradationIcon.width - parent.spacing
                anchors.verticalCenter: parent.verticalCenter
                text: root.degradation
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.onErrorContainer
                wrapMode: Text.WordWrap
            }
        }
    }

    // ---- Other devices' batteries, as in DMS's battery popout --------------------------------

    DCard {
        id: devicesCard
        readonly property var devices: root.withBattery ? BatteryService.peripheralDevices : []
        readonly property int columns: Math.min(devices.length, 4)
        width: parent.width
        height: devicesFlow.implicitHeight + pad * 2
        restRadius: Theme.cornerRadiusL
        visible: devices.length > 0

        Flow {
            id: devicesFlow
            width: parent.width

            Repeater {
                model: devicesCard.devices

                DeviceGauge {
                    required property var modelData
                    required property int index
                    width: devicesFlow.width / Math.max(1, devicesCard.columns)
                    name: modelData.name
                    percentage: modelData.percentage
                    iconName: modelData.charging ? "bolt" : modelData.icon
                    accent: index % 2 === 0 ? Theme.primary : Theme.tertiary
                    animated: root.active
                }
            }
        }
    }

    // ---- Each battery, when there are several, as in DMS's battery popout ----------------------

    DCollapsibleSection {
        width: parent.width
        visible: root.withBattery && root.multipleBatteries
        title: I18n.trFor("batteryPower", "Individual batteries")

        Column {
            width: parent.width
            spacing: Theme.spacingS

            Repeater {
                model: root.withBattery && root.multipleBatteries ? BatteryService.batteries : []

                DCard {
                    id: deviceCard
                    required property var modelData
                    required property int index
                    width: parent.width
                    height: deviceColumn.implicitHeight + pad * 2
                    restRadius: Theme.cornerRadiusL

                    Column {
                        id: deviceColumn
                        width: parent.width
                        spacing: Theme.spacingS

                        Row {
                            width: parent.width
                            spacing: Theme.spacingS

                            Column {
                                width: parent.width - (devicePercent.visible ? devicePercent.width + parent.spacing : 0)
                                spacing: Theme.spacingXXS

                                StyledText {
                                    width: parent.width
                                    text: deviceCard.modelData.model || I18n.trFor("batteryPower", "Battery %1").arg(deviceCard.index + 1)
                                    font.pixelSize: Theme.fontSizeMedium
                                    font.weight: Theme.fontWeightMedium
                                    color: Theme.onSurface
                                    wrapMode: Text.WordWrap
                                }

                                StyledText {
                                    width: parent.width
                                    text: deviceCard.modelData.nativePath
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.onSurfaceVariant
                                    elide: Text.ElideMiddle
                                }
                            }

                            StyledText {
                                id: devicePercent
                                anchors.verticalCenter: parent.verticalCenter
                                text: `${Math.round(deviceCard.modelData.percentage * 100)}%`
                                visible: deviceCard.modelData.ready && (deviceCard.modelData.percentage > 0 || deviceCard.modelData.state === UPowerDeviceState.Empty)
                                font.pixelSize: Theme.fontSizeLarge
                                font.weight: Theme.fontWeightMedium
                                color: Theme.onSurface
                            }
                        }

                        StyledText {
                            width: parent.width
                            text: BatteryService.translateBatteryState(deviceCard.modelData.state)
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.primary
                            wrapMode: Text.WordWrap
                        }

                        Row {
                            id: detailsRow
                            readonly property var values: root.deviceDetails(deviceCard.modelData)
                            width: parent.width
                            spacing: Theme.spacingS
                            visible: values.length > 0

                            Repeater {
                                model: detailsRow.values

                                DetailValue {
                                    required property var modelData
                                    width: (detailsRow.width - detailsRow.spacing * Math.max(0, detailsRow.values.length - 1)) / Math.max(1, detailsRow.values.length)
                                    label: modelData.label
                                    value: modelData.value
                                    valueColor: modelData.color
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Notes and links -----------------------------------------------------------------

    // Only when the reading is not what the plugin is for: UPower's slow rate.
    StyledText {
        width: parent.width
        visible: root.daemon !== null && root.daemon.source === "upower"
        text: root.texts.sourceDescription(root.daemon)
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.onSurfaceVariant
        wrapMode: Text.WordWrap
        leftPadding: Theme.spacingS
        rightPadding: Theme.spacingS
    }

    Row {
        anchors.right: parent.right
        spacing: Theme.spacingS

        DButton {
            visible: typeof root.openProcesses === "function"
            text: I18n.trFor("batteryPower", "Processes")
            iconName: "list_alt"
            variant: "tonal"
            onClicked: root.openProcesses()
        }

        // With the battery details, DMS's battery popout has nothing more: offer its settings.
        DButton {
            visible: root.withBattery ? typeof root.openBatterySettings === "function" : typeof root.openBattery === "function"
            text: root.withBattery ? I18n.trFor("batteryPower", "Battery settings") : I18n.trFor("batteryPower", "Battery")
            iconName: root.withBattery ? "settings" : "battery_full"
            variant: "tonal"
            onClicked: root.withBattery ? root.openBatterySettings() : root.openBattery()
        }
    }

    // A row of grouped tiles, hidden when empty.
    component TileRow: Row {
        id: row

        property var tiles: []

        width: root.width
        spacing: Theme.groupedListGap
        visible: tiles.length > 0

        Repeater {
            model: row.tiles

            StatTile {
                required property var modelData
                required property int index
                width: (row.width - row.spacing * (row.tiles.length - 1)) / row.tiles.length
                label: modelData.label
                value: modelData.value
                iconName: modelData.icon
                ratio: modelData.ratio
                warning: modelData.warning
                first: index === 0
                last: index === row.tiles.length - 1
            }
        }
    }

    // A tile of a grouped row: large outer corners, small inner ones, and the icon in a ring
    // that shows a ratio (the health), as in DMS's battery popout.
    component StatTile: DCard {
        id: tile

        property string label: ""
        property string value: ""
        property string iconName: ""
        property real ratio: -1
        property bool warning: false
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

            DRingGauge {
                width: Theme.buttonHeightXS
                height: width
                anchors.horizontalCenter: parent.horizontalCenter
                value: tile.ratio
                strokeWidth: Theme.outlineWidthFocused + Theme.dividerWidth
                trackGap: Theme.spacingXXS
                ringColor: tile.warning ? Theme.error : Theme.primary
                animated: root.active

                DIcon {
                    anchors.centerIn: parent
                    name: tile.iconName
                    size: tile.ratio >= 0 ? Theme.iconSizeSmall : Theme.iconSize
                    color: tile.warning ? Theme.error : Theme.primary
                }
            }

            StyledText {
                width: parent.width
                text: tile.value
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Theme.fontWeightMedium
                color: tile.warning ? Theme.error : Theme.onSurface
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

    // Another device's battery level as a ring, as in DMS's battery popout.
    component DeviceGauge: Item {
        id: device

        property string name: ""
        property int percentage: 0
        property string iconName: ""
        property color accent: Theme.primary
        property bool animated: true
        readonly property bool low: percentage <= SettingsData.batteryLowThreshold

        implicitHeight: deviceName.y + deviceName.implicitHeight

        DRingGauge {
            id: deviceRing
            width: Theme.iconButtonSize * 2
            height: width
            anchors.horizontalCenter: parent.horizontalCenter
            value: device.percentage / 100
            startAngle: 135
            spanAngle: 270
            strokeWidth: Theme.spacingXS + Theme.spacingXXS
            trackGap: Theme.spacingXXS
            ringColor: device.low ? Theme.error : device.accent
            animated: device.animated

            DIcon {
                anchors.centerIn: parent
                name: device.iconName
                size: Theme.iconSize
                color: device.low ? Theme.error : device.accent
            }
        }

        StyledText {
            id: deviceLevel
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: deviceRing.bottom
            text: String(device.percentage)
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            color: Theme.onSurface
        }

        StyledText {
            id: deviceName
            y: deviceLevel.y + deviceLevel.implicitHeight + Theme.spacingXXS
            width: parent.width
            text: device.name
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.onSurfaceVariant
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
    }

    component DetailValue: Column {
        id: detail

        property string label: ""
        property string value: ""
        property color valueColor: Theme.onSurface

        spacing: Theme.spacingXXS

        StyledText {
            width: parent.width
            text: detail.value
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            color: detail.valueColor
            wrapMode: Text.Wrap
        }

        StyledText {
            width: parent.width
            text: detail.label
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.onSurfaceVariant
            wrapMode: Text.WordWrap
        }
    }
}
