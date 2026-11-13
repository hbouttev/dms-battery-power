import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins
import qs.Services
import "logic/Power.js" as P

PluginSettings {
    id: root
    pluginId: "batteryPowerUsage"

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

    // ---- Reading --------------------------------------------------------------------

    SectionHeader {
        text: I18n.trFor("batteryPowerUsage", "Reading")
    }

    SliderSetting {
        settingKey: "refreshInterval"
        label: I18n.trFor("batteryPowerUsage", "Read every")
        description: I18n.trFor("batteryPowerUsage", "Only while a pill is on a visible bar, its panel is open, or this page is open.")
        defaultValue: P.DEFAULT_INTERVAL_SECONDS
        minimum: P.MIN_INTERVAL_SECONDS
        maximum: P.MAX_INTERVAL_SECONDS
        unit: "s"
        startIcon: "schedule"
    }

    SelectionSetting {
        settingKey: "averageReadings"
        label: I18n.trFor("batteryPowerUsage", "Smoothing")
        description: I18n.trFor("batteryPowerUsage", "Show the average of the last readings in the bar. Plugging in or unplugging starts a new average.")
        options: P.AVERAGE_CHOICES.map(n => ({
                    label: n === 1 ? I18n.trFor("batteryPowerUsage", "Off") : I18n.trFor("batteryPowerUsage", "Last %1 readings").arg(n),
                    value: String(n)
                }))
        defaultValue: "1"
    }

    SelectionSetting {
        settingKey: "battery"
        label: I18n.trFor("batteryPowerUsage", "Battery")
        description: I18n.trFor("batteryPowerUsage", "Automatic uses DMS_PREFERRED_BATTERY when it is set, otherwise adds up all laptop batteries.")
        visible: BatteryService.batteries.length > 1
        options: [
            {
                label: I18n.trFor("batteryPowerUsage", "Automatic"),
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
        text: I18n.trFor("batteryPowerUsage", "Power in the bar")
    }

    ToggleSetting {
        settingKey: "showPowerIcon"
        label: I18n.trFor("batteryPowerUsage", "Show the bolt icon")
        description: I18n.trFor("batteryPowerUsage", "Filled and in the accent color while charging. A plug shows instead when nothing flows and the battery is hidden.")
        defaultValue: true
    }

    SelectionSetting {
        settingKey: "decimals"
        label: I18n.trFor("batteryPowerUsage", "Decimals")
        description: I18n.trFor("batteryPowerUsage", "Automatic shows one decimal under 10 W and none above, like DMS's battery widget.")
        options: [
            {
                label: I18n.trFor("batteryPowerUsage", "Automatic"),
                value: "auto"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "None"),
                value: "0"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "One"),
                value: "1"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "Two"),
                value: "2"
            }
        ]
        defaultValue: "auto"
    }

    SelectionSetting {
        settingKey: "signs"
        label: I18n.trFor("batteryPowerUsage", "Sign")
        options: [
            {
                label: I18n.trFor("batteryPowerUsage", "+ while charging"),
                value: "charging"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "+ charging, − discharging"),
                value: "both"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "None"),
                value: "none"
            }
        ]
        defaultValue: "charging"
    }

    SelectionSetting {
        settingKey: "whenCharging"
        label: I18n.trFor("batteryPowerUsage", "While charging")
        description: I18n.trFor("batteryPowerUsage", "The charge rate is the power going into the battery, not what the laptop uses. When plugged in without charging, nothing is shown.")
        options: [
            {
                label: I18n.trFor("batteryPowerUsage", "Show the charge rate"),
                value: "show"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "Hide the power"),
                value: "hide"
            }
        ]
        defaultValue: "show"
    }

    ToggleSetting {
        settingKey: "stableWidth"
        label: I18n.trFor("batteryPowerUsage", "Fixed width")
        description: I18n.trFor("batteryPowerUsage", "Keep the room of two digits, so the pill does not change size between 0 and 99 W.")
        defaultValue: true
    }

    // ---- Battery in the bar -----------------------------------------------------------

    SectionHeader {
        text: I18n.trFor("batteryPowerUsage", "Battery in the bar")
    }

    StyledText {
        width: parent.width
        text: I18n.trFor("batteryPowerUsage", "Shows the battery like DMS's battery widget does, so this pill can replace it. Its colors follow the bar's battery color setting and the critical battery animation.")
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.Wrap
    }

    SelectionSetting {
        id: styleSetting
        settingKey: "batteryStyle"
        label: I18n.trFor("batteryPowerUsage", "Battery style")
        options: [
            {
                label: I18n.trFor("batteryPowerUsage", "Hidden"),
                value: "none"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "Icon"),
                value: "icon"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "Solid"),
                value: "solid"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "Outline"),
                value: "outline"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "Circle"),
                value: "ring"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "Duo (with the network)"),
                value: "duo"
            }
        ]
        defaultValue: "none"
    }

    readonly property bool batteryShown: P.normalizeBatteryStyle(styleSetting.value) !== "none"

    ToggleSetting {
        id: percentSetting
        settingKey: "showPercent"
        label: I18n.trFor("batteryPowerUsage", "Show percentage")
        visible: root.batteryShown
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "percentOnlyOnBattery"
        label: I18n.trFor("batteryPowerUsage", "Percentage only on battery")
        visible: root.batteryShown && percentSetting.value
        defaultValue: false
    }

    ToggleSetting {
        id: timeSetting
        settingKey: "showTime"
        label: I18n.trFor("batteryPowerUsage", "Show remaining time")
        visible: root.batteryShown
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "timeOnlyOnBattery"
        label: I18n.trFor("batteryPowerUsage", "Remaining time only on battery")
        visible: root.batteryShown && timeSetting.value === true
        defaultValue: false
    }

    // ---- Power panel --------------------------------------------------------------------

    SectionHeader {
        text: I18n.trFor("batteryPowerUsage", "Power panel")
    }

    SelectionSetting {
        settingKey: "panelContent"
        label: I18n.trFor("batteryPowerUsage", "Content")
        description: I18n.trFor("batteryPowerUsage", "With the battery, the panel also shows what DMS's battery popout does: health, capacity, temperature, other devices' batteries and each battery.")
        options: [
            {
                label: I18n.trFor("batteryPowerUsage", "Power and battery"),
                value: "full"
            },
            {
                label: I18n.trFor("batteryPowerUsage", "Power only"),
                value: "power"
            }
        ]
        defaultValue: "full"
    }

    ToggleSetting {
        settingKey: "showChart"
        label: I18n.trFor("batteryPowerUsage", "Show the chart")
        description: I18n.trFor("batteryPowerUsage", "The power over the last 10 minutes, or since the last plug or unplug.")
        defaultValue: true
    }

    // ---- Clicks ---------------------------------------------------------------------------

    SectionHeader {
        text: I18n.trFor("batteryPowerUsage", "Clicks")
    }

    SelectionSetting {
        settingKey: "leftClick"
        label: I18n.trFor("batteryPowerUsage", "Click")
        options: root.texts.clickOptions
        defaultValue: "panel"
    }

    SelectionSetting {
        settingKey: "rightClick"
        label: I18n.trFor("batteryPowerUsage", "Right click")
        description: I18n.trFor("batteryPowerUsage", "Switching the power profile cycles through them, like a right click on DMS's battery widget.")
        options: root.texts.clickOptions
        defaultValue: "profile"
    }

    ToggleSetting {
        settingKey: "scrollBrightness"
        label: I18n.trFor("batteryPowerUsage", "Scroll to change brightness")
        description: I18n.trFor("batteryPowerUsage", "Like scrolling on DMS's battery widget.")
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
