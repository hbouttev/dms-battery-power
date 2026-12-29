import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins
import qs.Services
import qs.Widgets
import "logic/Power.js" as P

// Bar pill and popout. One instance per bar and screen; all of them read the same daemon.
// The battery part draws DMS's own battery meter, with the same options and colors as DMS's
// battery pill, so this pill can take its place.
PluginComponent {
    id: root

    property var popoutService: null

    readonly property var daemon: pluginService?.pluginDaemonInstances?.[pluginId] ?? null
    readonly property PowerTexts texts: PowerTexts {}

    // Only a pill on a visible bar (or its open popout) asks for readings. DMS also creates
    // instances without a bar, which must not keep the daemon reading.
    readonly property bool wantsReadings: surfaceContext !== null && (surfaceLive || interactionActive)
    readonly property string consumerKey: `widget-${Math.random().toString(36).slice(2)}`

    onWantsReadingsChanged: daemon?.setConsumer(consumerKey, wantsReadings)
    onDaemonChanged: daemon?.setConsumer(consumerKey, wantsReadings)
    Component.onDestruction: daemon?.setConsumer(consumerKey, false)
    Component.onCompleted: _applyClickActions()

    // ---- Settings -------------------------------------------------------------------

    readonly property string leftAction: P.normalizeClick(pluginData.leftClick, "panel")
    readonly property string rightAction: P.normalizeClick(pluginData.rightClick, "profile")
    readonly property bool scrollBrightness: pluginData.scrollBrightness === true
    readonly property bool showPowerIcon: pluginData.showPowerIcon !== false
    readonly property string decimals: P.normalizeDecimals(pluginData.decimals)
    readonly property string signMode: P.normalizeSignMode(pluginData.signs)
    readonly property bool hideWhileCharging: pluginData.whenCharging === "hide"
    readonly property bool stableWidth: pluginData.stableWidth !== false
    readonly property bool showChart: pluginData.showChart === true
    readonly property bool panelWithBattery: pluginData.panelContent !== "power"
    readonly property bool profileSegments: pluginData.profileStyle === "segments"
    readonly property bool detailsExpanded: pluginData.detailsExpanded === true

    readonly property string batteryStyle: P.normalizeBatteryStyle(pluginData.batteryStyle)
    readonly property bool batteryUpright: pluginData.batteryDirection === "vertical"
    readonly property bool percentOnlyOnBattery: pluginData.percentOnlyOnBattery === true
    readonly property bool showPercent: pluginData.showPercent !== false && !(percentOnlyOnBattery && BatteryService.isPluggedIn)
    readonly property bool showTime: pluginData.showTime === true
    readonly property bool timeOnlyOnBattery: pluginData.timeOnlyOnBattery === true

    // ---- Power part -------------------------------------------------------------------

    readonly property var sample: daemon ? daemon.sample : P.unavailableSample()
    readonly property real shownWatts: daemon ? daemon.displayWatts : NaN
    readonly property bool batteryShown: batteryStyle !== "none" && BatteryService.batteryAvailable
    readonly property string segment: daemon && daemon.source === "" ? (batteryShown ? "none" : "plug") : P.powerSegment(sample, hideWhileCharging, batteryShown)
    readonly property string powerSign: P.signFor(sample.direction, signMode)
    readonly property string powerText: {
        if (segment === "unavailable")
            return "–";
        if (segment !== "value")
            return "";
        return P.formatWatts(shownWatts, {
            decimals: decimals,
            sign: powerSign,
            decimalPoint: texts.decimalPoint
        });
    }
    readonly property string powerReserve: stableWidth && segment === "value" ? P.reserveTwoDigits(powerText) : ""
    // Vertical bars are narrow: the number on one line, at most one decimal, the unit below.
    readonly property string verticalPowerText: {
        if (segment === "unavailable")
            return "–";
        if (segment !== "value")
            return "";
        const compact = decimals === "0" || shownWatts >= 9.95 ? "0" : "1";
        return `${P.formatWatts(shownWatts, {
            decimals: compact,
            sign: powerSign,
            decimalPoint: texts.decimalPoint
        }).slice(0, -1)}\nW`;
    }
    readonly property bool powerIconShown: segment === "plug" || (segment !== "none" && showPowerIcon)
    // The daemon's pluggedIn, which corrects UPower when it missed an unplug. The battery part
    // below keeps BatteryService's, as DMS's battery pill does.
    readonly property bool plugIcon: segment === "plug" || (segment === "value" && P.usesPlugIcon(sample.direction, daemon ? daemon.pluggedIn : BatteryService.isPluggedIn))
    readonly property string powerIcon: plugIcon ? "power" : "bolt"
    readonly property color powerIconColor: {
        if (segment === "unavailable")
            return Theme.surfaceTextMedium;
        if (sample.direction === "charging" || plugIcon)
            return Theme.primary;
        return Theme.widgetIconColor;
    }

    // ---- Battery part, as in DMS's battery pill (Modules/DBar/Widgets/Battery.qml) ------

    readonly property bool meterStyle: batteryStyle !== "none" && batteryStyle !== "icon"
    readonly property string batteryColorMode: barConfig?.batteryColorMode ?? SettingsData.barConfigDefault("batteryColorMode")
    readonly property bool noBackground: barConfig?.noBackground ?? false
    readonly property bool critical: SettingsData.batteryCriticalAnimation && BatteryService.isCriticalBattery && !BatteryService.isCharging
    property real criticalPulse: 0
    property int criticalTick: 0
    readonly property color criticalColor: mixColor(Theme.error, Theme.widgetTextColor, criticalPulse)
    readonly property color batteryIconColor: critical ? criticalColor : BatteryService.colorFor(batteryColorMode, BatteryService.batteryLevel, BatteryService.isCharging, Theme.widgetIconColor, BatteryService.isPluggedIn, Theme.widgetActiveIconColor)
    readonly property color batteryTextColor: {
        if (critical)
            return criticalColor;
        const low = BatteryService.isLowBattery && !BatteryService.isCharging;
        return low && ["primary", "lowcharging"].includes(batteryColorMode) ? Theme.error : Theme.widgetTextColor;
    }
    readonly property string batteryTimeText: {
        if (!showTime || (timeOnlyOnBattery && BatteryService.isPluggedIn))
            return "";
        const time = P.showsTime(sample.direction, BatteryService.isCharging) ? BatteryService.formatTimeRemaining() : "Unknown";
        return time !== "Unknown" ? time : "";
    }
    readonly property string batteryIcon: BatteryService.isLowBattery && !BatteryService.isCharging ? "battery_alert" : BatteryService.getBatteryIcon()
    // On a horizontal bar, only a horizontal solid meter has room for the percentage.
    readonly property bool percentInMeter: batteryStyle === "solid" && !batteryUpright
    readonly property bool percentBeside: showPercent && !percentInMeter
    readonly property string batterySideText: {
        if (!batteryShown)
            return "";
        const parts = percentBeside ? [`${BatteryService.displayBatteryLevelText}%`] : [];
        if (batteryTimeText)
            parts.push(percentBeside ? `(${batteryTimeText})` : batteryTimeText);
        return parts.join(" ");
    }
    readonly property string verticalBatteryText: {
        if (!batteryShown)
            return "";
        const lines = showPercent ? [BatteryService.displayBatteryLevelText] : [];
        if (batteryTimeText)
            lines.push(P.verticalDuration(BatteryService.estimatedSeconds()));
        return lines.join("\n");
    }

    function mixColor(from, to, progress) {
        return Qt.rgba(from.r + (to.r - from.r) * progress, from.g + (to.g - from.g) * progress, from.b + (to.b - from.b) * progress, from.a + (to.a - from.a) * progress);
    }

    // Stepped like DMS's own, which avoids repainting the bar at the full refresh rate.
    Timer {
        interval: 50
        repeat: true
        running: root.critical && root.batteryShown && root.surfaceLive && !Theme.reduceMotion
        onRunningChanged: {
            root.criticalTick = 0;
            root.criticalPulse = 0;
        }
        onTriggered: {
            root.criticalTick = (root.criticalTick + 1) % 40;
            root.criticalPulse = 1 - Math.abs(20 - root.criticalTick) / 20;
        }
    }

    // ---- Actions ----------------------------------------------------------------------

    function runAction(action) {
        switch (action) {
        case "panel":
            openPanel();
            break;
        case "battery":
            openShellPopout(popoutService?.batteryPopoutLoader, "battery");
            break;
        case "processes":
            openShellPopout(popoutService?.processListPopoutLoader, "processes");
            break;
        case "profile":
            cycleProfile();
            break;
        case "settings":
            openSettings();
            break;
        }
    }

    // Opens this widget's popout, bypassing pillClickAction.
    function openPanel() {
        const action = pillClickAction;
        pillClickAction = null;
        triggerPopout();
        pillClickAction = action;
    }

    // Opens one of DMS's popouts under this pill, the way DMS opens it under its own pills
    // (mode "click" or "hover"). Through its loader: DMS loads these popouts on demand, and
    // popoutService.toggleBattery() and toggleProcessList() do nothing until one of DMS's own
    // pills has loaded them.
    function openShellPopout(loader, trigger, mode = "click") {
        if (!loader)
            return;
        loader.active = true;
        const show = () => {
            const popout = loader.item;
            const anchor = popout ? pillAnchor() : null;
            if (!anchor)
                return;
            popout.setTriggerPosition(anchor.trigger.x, anchor.trigger.y, anchor.trigger.width, anchor.section, anchor.screen, anchor.position, anchor.thickness, anchor.spacing, anchor.config, root);
            if (typeof popout.prepareForTrigger === "function")
                popout.prepareForTrigger(trigger, mode);
            const triggerId = `${popoutTriggerId}:${trigger}`;
            if (mode === "hover")
                PopoutManager.requestHoverPopout(popout, undefined, triggerId);
            else
                PopoutManager.requestPopout(popout, undefined, triggerId);
        };
        if (loader.item)
            show();
        else
            Qt.callLater(show);
    }

    // Called by DMS on hover when the bar opens popouts on hover. PluginComponent's own runs the
    // click action, which would switch the power profile or open the settings on hover: this
    // opens the popout a left click opens, or this widget's popout when the click opens none.
    function triggerHoverPopout() {
        switch (leftAction) {
        case "battery":
            openShellPopout(popoutService?.batteryPopoutLoader, "battery", "hover");
            return;
        case "processes":
            openShellPopout(popoutService?.processListPopoutLoader, "processes", "hover");
            return;
        }
        // PluginComponent's popout, which it does not expose by name.
        const popout = Array.from(children).find(child => child.pluginContent !== undefined);
        if (popout && positionPopout())
            PopoutManager.requestHoverPopout(popout, undefined, popoutTriggerId);
    }

    // Same as a right click on DMS's battery pill.
    function cycleProfile() {
        if (!PowerProfileWatcher.available) {
            ToastService?.showError(I18n.trFor("batteryPower", "power-profiles-daemon not available"));
            return;
        }
        PowerProfileWatcher.cycleProfile();
    }

    function openSettings() {
        closePopout();
        PopoutService.openSettingsWithTab(`plugin:${pluginId}`);
    }

    property real _wheelAccumulator: 0

    // Same as scrolling on DMS's battery pill.
    function scroll(wheel) {
        let delta = wheel.angleDelta.y;
        if (delta === 0)
            return;
        // A touchpad sends small steps: wait for a full notch's worth.
        if (Math.abs(delta) !== 120) {
            _wheelAccumulator += delta;
            if (Math.abs(_wheelAccumulator) < 500)
                return;
            delta = _wheelAccumulator;
            _wheelAccumulator = 0;
        }
        if (!BrightnessService.brightnessAvailable)
            return;
        const level = Math.max(0, Math.min(100, BrightnessService.brightnessLevel + (delta > 0 ? 5 : -5)));
        BrightnessService.setBrightness(level, "", false);
    }

    // Assigned rather than bound: openPanel() swaps pillClickAction for a moment.
    function _applyClickActions() {
        pillClickAction = leftAction === "panel" ? null : () => root.runAction(root.leftAction);
        pillRightClickAction = () => root.runAction(root.rightAction);
    }

    onLeftActionChanged: _applyClickActions()
    onRightActionChanged: _applyClickActions()

    // ---- Popout ---------------------------------------------------------------------

    popoutWidth: Theme.iconButtonSize * 11

    popoutContent: Component {
        // No title bar: like DMS's battery popout, the hero card says what this is.
        PopoutComponent {
            id: popout

            DFlickable {
                id: scroller
                readonly property real maxHeight: (popout.parentPopout?.maxBodyHeight || Infinity) - PopoutMetrics.contentPadding * 2
                width: parent.width
                height: Math.min(contentHeight, maxHeight)
                contentHeight: panel.implicitHeight
                clip: true

                PowerPanel {
                    id: panel
                    width: scroller.width
                    daemon: root.daemon
                    active: root.interactionActive
                    showChart: root.showChart
                    withBattery: root.panelWithBattery
                    profileSegments: root.profileSegments
                    detailsExpanded: root.detailsExpanded
                    saveDetailsExpanded: expanded => root.pluginService?.savePluginData(root.pluginId, "detailsExpanded", expanded)
                    openSettings: () => root.openSettings()
                    openBattery: () => {
                        popout.closePopout?.();
                        root.openShellPopout(root.popoutService?.batteryPopoutLoader, "battery");
                    }
                    openBatterySettings: () => {
                        popout.closePopout?.();
                        PopoutService.openSettingsWithTab("battery");
                    }
                    openProcesses: () => {
                        popout.closePopout?.();
                        root.openShellPopout(root.popoutService?.processListPopoutLoader, "processes");
                    }
                }
            }
        }
    }

    // ---- Bar pill -----------------------------------------------------------------------

    horizontalBarPill: Component {
        PillArea {
            content: Row {
                spacing: Theme.spacingXS

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.batteryShown
                    spacing: root.noBackground ? 1 : 2

                    DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.meterStyle
                        name: root.batteryIcon
                        rotation: root.batteryUpright ? 0 : 90
                        size: Theme.barIconSize(root.barThickness, -4, root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)
                        color: root.batteryIconColor
                    }

                    BatteryMeter {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.meterStyle
                        vertical: root.batteryUpright
                        showNumber: root.showPercent && root.percentInMeter
                        meterStyle: root.batteryStyle
                        singleTextColor: true
                        colorMode: root.batteryColorMode
                        neutralColor: Theme.widgetIconColor
                        accentColor: Theme.widgetActiveIconColor
                        colorOverride: root.critical ? root.criticalColor : "transparent"
                        maxDiameter: root.widgetThickness - Theme.spacingXS
                        maxLength: root.batteryStyle === "solid" && root.batteryUpright ? Math.min(thickness, maxDiameter) : 0
                        thickness: Theme.barIconSize(root.barThickness, -4, root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)
                        fontSize: root.textSize
                    }

                    NumericText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: text !== ""
                        text: root.batterySideText
                        font.pixelSize: root.textSize
                        color: root.batteryTextColor
                    }
                }

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.powerIconShown || root.powerText !== ""
                    spacing: 1

                    DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.powerIconShown
                        name: root.powerIcon
                        filled: root.sample.direction === "charging"
                        size: root.iconSize
                        color: root.powerIconColor
                    }

                    NumericText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: text !== ""
                        text: root.powerText
                        reserveText: root.powerReserve
                        font.pixelSize: root.textSize
                        color: root.segment === "unavailable" ? Theme.surfaceTextMedium : Theme.widgetTextColor
                    }
                }
            }
        }
    }

    verticalBarPill: Component {
        PillArea {
            content: Column {
                spacing: Theme.spacingXS

                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: root.batteryShown
                    spacing: 1

                    DIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: !root.meterStyle
                        name: root.batteryIcon
                        rotation: root.batteryUpright ? 0 : 90
                        size: root.iconSizeLarge
                        color: root.batteryIconColor
                    }

                    BatteryMeter {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.meterStyle
                        vertical: root.batteryUpright
                        showNumber: false
                        meterStyle: root.batteryStyle
                        singleTextColor: true
                        colorMode: root.batteryColorMode
                        neutralColor: Theme.widgetIconColor
                        accentColor: Theme.widgetActiveIconColor
                        colorOverride: root.critical ? root.criticalColor : "transparent"
                        maxDiameter: root.widgetThickness - Theme.spacingXS
                        maxLength: root.batteryStyle === "solid" && !root.batteryUpright ? maxDiameter : 0
                        thickness: root.iconSizeLarge
                    }

                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: text !== ""
                        text: root.verticalBatteryText
                        font.pixelSize: root.textSize
                        color: root.batteryTextColor
                        horizontalAlignment: Text.AlignHCenter
                    }
                }

                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: root.powerIconShown || root.verticalPowerText !== ""
                    spacing: 1

                    DIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.powerIconShown
                        name: root.powerIcon
                        filled: root.sample.direction === "charging"
                        size: root.iconSize
                        color: root.powerIconColor
                    }

                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: text !== ""
                        text: root.verticalPowerText
                        font.pixelSize: root.textSize
                        color: root.segment === "unavailable" ? Theme.surfaceTextMedium : Theme.widgetTextColor
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
        }
    }

    // The pill's content, with a wheel area over it when brightness scrolling is on. The area
    // takes no buttons and no hover, so clicks and hover still reach the pill below.
    component PillArea: Item {
        id: area

        property Item content: null

        implicitWidth: content ? content.implicitWidth : 0
        implicitHeight: content ? content.implicitHeight : 0
        onContentChanged: {
            if (!content)
                return;
            content.parent = area;
            content.anchors.centerIn = area;
        }

        MouseArea {
            z: 1
            anchors.fill: parent
            enabled: root.scrollBrightness
            acceptedButtons: Qt.NoButton
            onWheel: event => root.scroll(event)
        }
    }
}
