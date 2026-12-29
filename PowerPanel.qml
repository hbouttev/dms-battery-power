import QtQuick
import Quickshell.Services.UPower
import qs.Common
import qs.DCommon.Widgets
import qs.Services
import qs.Widgets
import "logic/Power.js" as P

// The popout's content. Laid out like DMS's battery popout: one card with a large number, the
// battery's level, the power profile and statistics as grouped tiles, then other devices'
// batteries and each battery. The number is the power instead of the percentage, and the card
// can hold a chart of it. withBattery adds what DMS's battery popout shows, so that popout is
// not needed. Readings few people need (voltage, current, capacity, temperature, cycles) sit
// in collapsed details, which stay as the user leaves them. State lives in the daemon; this
// only renders it.
Column {
    id: root

    property var daemon: null
    property bool active: false
    property bool showChart: true
    property bool withBattery: true
    property bool profileSegments: false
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
    readonly property bool pluggedIn: daemon ? daemon.pluggedIn : BatteryService.isPluggedIn
    readonly property bool levelLow: BatteryService.isLowBattery && !BatteryService.isCharging
    // DMS's popout colors: the accent, red when low, green while charging.
    readonly property color accent: BatteryService.colorFor("primary", BatteryService.batteryLevel, charging, Theme.surfaceText)
    readonly property real chargeLimit: {
        const limit = SettingsData.batteryChargeLimit;
        return !SettingsData.batteryScaleToChargeLimit && limit > 0 && limit < 100 ? limit : 100;
    }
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
            values.push(tileData(I18n.trFor("batteryPower", "Health"), `${health}%`, "ecg_heart", health < 80));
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
        if (withBattery && BatteryService.batteryCapacity > 0)
            values.push(tileData(I18n.trFor("batteryPower", "Capacity"), texts.number(BatteryService.batteryCapacity, 1, "Wh"), "battery_full"));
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

    function tileData(label, value, icon, warning = false) {
        return {
            label,
            value,
            icon,
            warning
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

    DCard {
        width: parent.width
        height: mainColumn.implicitHeight + pad * 2
        pad: Theme.spacingL
        restRadius: Theme.cornerRadiusL

        Column {
            id: mainColumn
            width: parent.width
            spacing: Theme.spacingM

            // ---- Hero ---------------------------------------------------------------------

            Item {
                width: parent.width
                height: heroColumn.implicitHeight

                Column {
                    id: heroColumn
                    width: parent.width
                    spacing: Theme.spacingS

                    StyledText {
                        anchors.left: parent.left
                        width: parent.width - heroActions.width
                        text: root.texts.directionLabel(root.sample, root.pluggedIn)
                        horizontalAlignment: Text.AlignLeft
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Theme.fontWeightMedium
                        color: Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                    }

                    // The number and its smaller unit, or a word when nothing flows.
                    Item {
                        readonly property bool hasWatts: root.sample.available && root.sample.direction !== "idle"
                        readonly property string label: root.texts.heroTitle(root.sample, root.shownWatts)

                        width: parent.width
                        height: hasWatts ? Theme.fontSizeDisplayLarge : heroNumber.implicitHeight

                        StyledText {
                            id: heroNumber
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: parent.hasWatts ? parent.label.replace(/ W$/, "") : parent.label
                            font.pixelSize: parent.hasWatts ? Theme.fontSizeDisplayLarge : Theme.fontSizeXXLarge
                            font.weight: Theme.fontWeightMedium
                            color: root.sample.available ? root.accent : Theme.onSurfaceVariant
                        }

                        StyledText {
                            anchors.left: heroNumber.right
                            anchors.leftMargin: Theme.spacingXS
                            anchors.baseline: heroNumber.baseline
                            visible: parent.hasWatts
                            text: "W"
                            font.pixelSize: Math.round(Theme.fontSizeDisplayLarge / 2)
                            color: root.accent
                        }
                    }

                    StyledText {
                        width: parent.width
                        visible: text !== ""
                        text: root.batteryLine
                        font.pixelSize: Theme.fontSizeMedium
                        color: root.levelLow ? Theme.error : Theme.surfaceText
                        wrapMode: Text.WordWrap
                    }

                    // The battery's level, up to the charge limit. It waves while charging, away
                    // from both ends, as in DMS.
                    M3WaveProgress {
                        readonly property real level: BatteryService.displayBatteryLevel

                        width: parent.width
                        implicitHeight: lineWidth + 2 * amp
                        visible: BatteryService.hasBatteryReading
                        value: level / 100
                        limit: root.chargeLimit / 100
                        lineWidth: Theme.spacingS
                        wavelength: 40
                        amp: 3
                        isPlaying: root.active && root.charging && !Theme.reduceMotion && level > 10 && level < 95
                        trackGap: 5
                        roundEnds: true
                        showPlayhead: false
                        showStopDot: true
                        mirrored: I18n.isRtl
                        fillColor: root.accent
                        trackColor: Theme.secondaryContainer
                    }
                }

                // The same two buttons as DMS's battery popout: this widget's settings, then the
                // battery's.
                Row {
                    id: heroActions
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: -Theme.spacingS
                    spacing: Theme.spacingXXS

                    DActionButton {
                        visible: typeof root.openSettings === "function"
                        iconName: "edit"
                        iconSize: Theme.iconSize
                        buttonSize: Theme.iconButtonSize
                        tooltipText: I18n.trFor("batteryPower", "Plugin settings")
                        Accessible.name: tooltipText
                        onClicked: root.openSettings()
                    }

                    DActionButton {
                        visible: typeof root.openBatterySettings === "function"
                        iconName: "settings"
                        iconSize: Theme.iconSize
                        buttonSize: Theme.iconButtonSize
                        tooltipText: I18n.trFor("batteryPower", "Battery settings")
                        Accessible.name: tooltipText
                        onClicked: root.openBatterySettings()
                    }
                }
            }

            // ---- Chart --------------------------------------------------------------------

            Column {
                width: parent.width
                spacing: Theme.spacingS
                visible: root.showChart && root.stats !== null && root.stats.count >= 2

                SectionTitle {
                    text: root.texts.chartTitle(root.stats)
                }

                // The latest run in one direction, from its first reading, so a short history
                // still spans the card.
                PowerChart {
                    width: parent.width
                    points: root.stats ? root.stats.times.map((t, i) => ({
                                t: t,
                                watts: root.stats.values[i],
                                direction: root.stats.direction
                            })) : []
                    rangeStart: root.stats ? root.stats.since : 0
                    rangeEnd: root.now
                    maxGapMs: root.daemon ? root.daemon.maxGapMs : 60000
                }
            }

            Row {
                visible: root.showChart && root.sample.direction === "idle"
                spacing: Theme.spacingS

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "show_chart"
                    size: Theme.iconSizeSmall
                    color: Theme.onSurfaceVariant
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.trFor("batteryPower", "No power to chart")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.onSurfaceVariant
                }
            }

            // ---- Power profile -----------------------------------------------------------------

            Column {
                id: profileSection
                readonly property var profiles: PowerProfileWatcher.availableProfiles
                readonly property int currentIndex: profiles.indexOf(PowerProfileWatcher.currentProfile)

                function choose(index) {
                    if (!PowerProfileWatcher.applyProfile(profiles[index]))
                        ToastService.showError(I18n.trFor("batteryPower", "Failed to set power profile"));
                }

                width: parent.width
                spacing: Theme.spacingS
                visible: PowerProfileWatcher.available

                SectionTitle {
                    visible: !root.profileSegments
                    text: I18n.trFor("batteryPower", "Power profile")
                }

                DButtonGroup {
                    width: parent.width
                    visible: root.profileSegments
                    fillWidth: true
                    checkEnabled: false
                    selectedColor: Theme.primary
                    selectedContentColor: Theme.onPrimary
                    optionIconSize: Theme.iconSizeSmall + Theme.spacingXS
                    textSize: Theme.fontSizeSmall
                    model: profileSection.profiles.map(profile => ({
                                text: Theme.getPowerProfileLabel(profile),
                                icon: Theme.getPowerProfileIcon(profile),
                                filled: Theme.powerProfileIconFilled(profile)
                            }))
                    currentIndex: profileSection.currentIndex
                    onSelectionChanged: (index, selected) => {
                        if (selected)
                            profileSection.choose(index);
                    }
                }

                Row {
                    width: parent.width
                    visible: !root.profileSegments

                    Repeater {
                        model: profileSection.profiles

                        ProfileButton {
                            required property var modelData
                            required property int index
                            width: profileSection.width / Math.max(1, profileSection.profiles.length)
                            profile: modelData
                            selected: index === profileSection.currentIndex
                            onClicked: profileSection.choose(index)
                        }
                    }
                }
            }

            // ---- Statistics (grouped tiles) -------------------------------------------------

            TileGrid {
                tiles: root.mainTiles
            }

            TileGrid {
                tiles: detailsButton.expanded ? root.detailTiles : []
            }

            // ---- Links ----------------------------------------------------------------------

            Item {
                readonly property bool stacked: links.implicitWidth + detailsButton.implicitWidth > width

                width: parent.width
                height: detailsButton.y + detailsButton.height

                Row {
                    id: links
                    anchors.left: parent.left

                    DButton {
                        visible: typeof root.openProcesses === "function"
                        variant: "text"
                        text: I18n.trFor("batteryPower", "Processes")
                        iconName: "list_alt"
                        onClicked: root.openProcesses()
                    }

                    // With the battery, this popout already shows what DMS's does.
                    DButton {
                        visible: !root.withBattery && typeof root.openBattery === "function"
                        variant: "text"
                        text: I18n.trFor("batteryPower", "Battery")
                        iconName: "battery_full"
                        onClicked: root.openBattery()
                    }
                }

                // Low emphasis: most people never need these. Saved, so it opens the same way
                // next time.
                DButton {
                    id: detailsButton
                    property bool expanded: root.detailsExpanded
                    anchors.right: parent.right
                    y: parent.stacked ? links.height : 0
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
            }
        }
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

    // ---- Other devices' batteries, as in DMS's battery popout --------------------------------

    DCard {
        id: devicesCard
        readonly property var devices: root.withBattery ? BatteryService.peripheralDevices : []
        width: parent.width
        height: devicesColumn.implicitHeight + pad * 2
        pad: Theme.spacingS
        restRadius: Theme.cornerRadiusL
        visible: devices.length > 0

        Column {
            id: devicesColumn
            width: parent.width
            spacing: Theme.spacingXS

            Repeater {
                model: devicesCard.devices

                DeviceBar {
                    required property var modelData
                    width: devicesColumn.width
                    device: modelData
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

    // ---- Note ----------------------------------------------------------------------------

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

    component SectionTitle: StyledText {
        width: parent.width
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Theme.fontWeightMedium
        color: Theme.surfaceText
        elide: Text.ElideRight
    }

    // A profile as a round button over its name; the current one is a cookie shape that pops
    // when chosen, as in DMS.
    component ProfileButton: StyledButton {
        id: button

        property int profile: 0
        property bool selected: false

        height: face.height + Theme.spacingXS + profileLabel.implicitHeight
        checkable: true
        checked: selected
        Accessible.role: Accessible.RadioButton
        Accessible.name: profileLabel.text
        onSelectedChanged: {
            if (selected && root.active && !Theme.reduceMotion)
                pop.restart();
        }

        Item {
            id: face
            anchors.horizontalCenter: parent.horizontalCenter
            width: Theme.buttonHeightS
            height: width

            Rectangle {
                anchors.fill: parent
                anchors.margins: Theme.spacingXS
                visible: !button.selected
                radius: width / 2
                color: button.hovered ? Theme.chipSurfaceNested : Theme.chipSurface
            }

            DMaterialShape {
                id: cookie
                anchors.fill: parent
                visible: button.selected
                shape: "cookie9"
                color: Theme.primary
                // Drawn larger than shown, for smooth edges.
                layer.enabled: visible
                layer.smooth: true
                layer.mipmap: true
                layer.textureSize: Qt.size(Math.ceil(width * 4), Math.ceil(height * 4))

                NumberAnimation {
                    id: pop
                    target: cookie
                    property: "scale"
                    from: 0.7
                    to: 1
                    duration: Theme.expressiveDurations.expressiveFastSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                }
            }

            FocusRing {
                radius: width / 2
                visible: button.visualFocus
            }

            DIcon {
                anchors.centerIn: parent
                name: Theme.getPowerProfileIcon(button.profile)
                size: Theme.iconSize
                filled: button.selected && Theme.powerProfileIconFilled(button.profile)
                color: button.selected ? Theme.onPrimary : Theme.onSurfaceVariant
            }
        }

        StyledText {
            id: profileLabel
            anchors.bottom: parent.bottom
            width: parent.width
            text: Theme.getPowerProfileLabel(button.profile)
            font.pixelSize: Theme.fontSizeSmall
            font.weight: Theme.fontWeightMedium
            color: button.selected ? Theme.primary : Theme.onSurfaceVariant
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
    }

    // Grouped tiles in two columns, hidden when empty. An odd last tile takes the whole row.
    component TileGrid: Flow {
        id: grid

        property var tiles: []
        readonly property real cellWidth: Math.floor((width - spacing) / 2)

        width: parent.width
        spacing: Theme.groupedListGap
        visible: tiles.length > 0
        LayoutMirroring.enabled: I18n.isRtl

        Repeater {
            model: grid.tiles

            StatTile {
                required property var modelData
                required property int index
                readonly property bool wide: index === grid.tiles.length - 1 && index % 2 === 0

                width: wide ? grid.width : grid.cellWidth
                label: modelData.label
                value: modelData.value
                iconName: modelData.icon
                warning: modelData.warning
                atTop: index < 2
                atBottom: index >= grid.tiles.length - (grid.tiles.length % 2 === 0 ? 2 : 1)
                atStart: index % 2 === 0
                atEnd: index % 2 === 1 || wide
            }
        }
    }

    // A tile of a group: large corners on the group's outside, small ones between tiles.
    component StatTile: DCard {
        id: tile

        property string label: ""
        property string value: ""
        property string iconName: ""
        property bool warning: false
        property bool atTop: false
        property bool atBottom: false
        property bool atStart: false
        property bool atEnd: false
        readonly property bool atLeft: I18n.isRtl ? atEnd : atStart
        readonly property bool atRight: I18n.isRtl ? atStart : atEnd

        function corner(outside) {
            return outside ? Theme.cornerRadiusM : Theme.groupedListInnerRadius;
        }

        height: tileRow.implicitHeight + pad * 2
        color: Theme.chipSurface
        restRadius: Theme.groupedListInnerRadius
        topLeftRadius: corner(atTop && atLeft)
        topRightRadius: corner(atTop && atRight)
        bottomLeftRadius: corner(atBottom && atLeft)
        bottomRightRadius: corner(atBottom && atRight)

        Row {
            id: tileRow
            width: parent.width
            spacing: Theme.spacingM

            DIcon {
                id: tileIcon
                anchors.verticalCenter: parent.verticalCenter
                name: tile.iconName
                size: Theme.iconSizeLarge
                color: tile.warning ? Theme.error : Theme.primary
            }

            Column {
                width: parent.width - tileIcon.width - parent.spacing
                anchors.verticalCenter: parent.verticalCenter

                StyledText {
                    width: parent.width
                    text: tile.value
                    horizontalAlignment: Text.AlignLeft
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Theme.fontWeightBold
                    color: tile.warning ? Theme.error : Theme.surfaceText
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    text: tile.label
                    horizontalAlignment: Text.AlignLeft
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.onSurfaceVariant
                    elide: Text.ElideRight
                }
            }
        }
    }

    // Another device's battery: a bar filled to its level, with its name over it.
    component DeviceBar: Rectangle {
        id: bar

        property var device: null
        readonly property color accent: BatteryService.colorFor("primary", device.percentage, device.charging, Theme.surfaceText)

        height: Theme.buttonHeightM - Theme.spacingXS
        radius: height / 2
        color: Theme.surfaceContainerHighest

        // Never narrower than a circle, so a low device still shows its level behind the icon.
        Rectangle {
            anchors.left: parent.left
            height: parent.height
            visible: !bar.device.unknown
            width: Math.max(height, bar.width * bar.device.percentage / 100)
            radius: bar.radius
            color: Theme.blend(bar.color, bar.accent, 0.45)
        }

        Row {
            id: deviceRow
            readonly property real inset: (bar.height - deviceIcon.height) / 2
            x: inset
            width: parent.width - inset * 2
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacingL

            DIcon {
                id: deviceIcon
                anchors.verticalCenter: parent.verticalCenter
                name: bar.device.icon
                size: Theme.iconSize
                color: Theme.surfaceText
            }

            StyledText {
                width: parent.width - deviceIcon.width - deviceLevel.width - parent.spacing * 2
                anchors.verticalCenter: parent.verticalCenter
                text: bar.device.name
                horizontalAlignment: Text.AlignLeft
                font.weight: Theme.fontWeightMedium
                color: Theme.surfaceText
                elide: Text.ElideRight
            }

            Row {
                id: deviceLevel
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.spacingXXS

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: bar.device.unknown ? "–" : `${bar.device.percentage}%`
                    font.weight: Theme.fontWeightMedium
                    color: Theme.surfaceText
                }

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: bar.device.charging
                    name: "bolt"
                    size: Theme.iconSizeSmall
                    filled: true
                    color: Theme.surfaceText
                }
            }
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
