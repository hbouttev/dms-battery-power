import QtQuick
import qs.Common
import qs.DCommon.Widgets
import "logic/Power.js" as P

// The power over time, laid out like DMS's battery history chart (Settings, Battery): from 0
// to a round scale with lines and labels at the top, the half and 0, straight segments, the
// discharge in the primary color and the charge in the tertiary one. Optionally a time axis
// and a hover point, which the parent shows as it likes (hoverPoint).
Item {
    id: root

    // P.ChartPoint[], oldest first
    property var points: []
    property real rangeStart: 0
    property real rangeEnd: 1
    // Longer without a reading is drawn as a hole.
    property real maxGapMs: 60000
    property bool timeAxis: false
    property bool hoverable: false

    readonly property PowerTexts texts: PowerTexts {}
    readonly property var shownPoints: points.filter(p => p.t >= rangeStart && p.t <= rangeEnd)
    readonly property var segments: P.chartSegments(shownPoints, maxGapMs)
    readonly property real scaleMax: P.chartScale(P.chartPeak(shownPoints))
    readonly property real span: Math.max(1, rangeEnd - rangeStart)
    readonly property string timeFormat: SettingsData.use24HourClock !== false ? "HH:mm" : "h:mm AP"
    // The reading nearest the pointer, within a gap's reach.
    readonly property var hoverPoint: {
        if (!hoverArea.containsMouse || shownPoints.length === 0)
            return null;
        const t = rangeStart + hoverArea.mouseX / Math.max(1, plot.width) * span;
        let best = null;
        for (const p of shownPoints) {
            if (best === null || Math.abs(p.t - t) < Math.abs(best.t - t))
                best = p;
        }
        return Math.abs(best.t - t) <= maxGapMs ? best : null;
    }

    function kindColor(kind) {
        if (kind === "charging")
            return Theme.tertiary;
        return kind === "discharging" ? Theme.primary : Theme.outline;
    }

    function label(watts) {
        const digits = Number.isInteger(watts) ? "0" : Number.isInteger(Math.round(watts * 1000) / 100) ? "1" : "2";
        return texts.watts(watts, digits);
    }

    function timeX(t) {
        return (t - rangeStart) / span * plot.width;
    }

    function valueY(watts) {
        return plot.y + (1 - watts / scaleMax) * plot.height;
    }

    implicitHeight: Theme.iconButtonSize * 2

    Item {
        id: chartArea
        width: parent.width
        height: parent.height - (root.timeAxis ? timeLabels.height + Theme.spacingXS : 0)

        // The top and half labels are the widest; 0 is always narrower.
        readonly property real axisWidth: Math.max(topMetrics.implicitWidth, halfMetrics.implicitWidth)

        StyledText {
            id: topMetrics
            visible: false
            font.pixelSize: Theme.fontSizeSmall
            text: root.label(root.scaleMax)
        }

        StyledText {
            id: halfMetrics
            visible: false
            font.pixelSize: Theme.fontSizeSmall
            text: root.label(root.scaleMax / 2)
        }

        Repeater {
            model: [1, 0.5, 0]

            Item {
                id: gridLine
                required property real modelData
                readonly property real lineY: root.valueY(root.scaleMax * modelData)

                anchors.fill: parent

                Rectangle {
                    width: plot.width
                    height: Theme.dividerWidth
                    y: gridLine.lineY - height / 2
                    color: Theme.outlineVariant
                }

                StyledText {
                    anchors.right: parent.right
                    y: Math.max(0, Math.min(parent.height - height, gridLine.lineY - height / 2))
                    text: root.label(root.scaleMax * gridLine.modelData)
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.onSurfaceVariant
                }
            }
        }

        // As DMS's battery history chart: lines inset a little, straight segments (a smoothed
        // curve can rise above the real peak).
        Item {
            id: plot
            y: Theme.spacingXS
            width: parent.width - chartArea.axisWidth - Theme.spacingS
            height: parent.height - Theme.spacingXS * 2

            Repeater {
                model: root.segments

                DSparkline {
                    required property var modelData
                    anchors.fill: parent
                    values: modelData.values
                    xValues: modelData.times
                    minimumX: root.rangeStart
                    maximumX: root.rangeEnd
                    minimum: 0
                    maximum: root.scaleMax
                    insetTop: 0
                    insetBottom: 0
                    curved: false
                    lineColor: root.kindColor(modelData.kind)
                    showDots: modelData.values.length === 1
                    dotRadius: Theme.spacingXXS
                }
            }

            Rectangle {
                visible: root.hoverPoint !== null
                x: root.timeX(root.hoverPoint?.t ?? 0) - width / 2
                width: Theme.dividerWidth
                height: parent.height
                color: Theme.outline
            }

            Rectangle {
                visible: root.hoverPoint !== null
                x: root.timeX(root.hoverPoint?.t ?? 0) - width / 2
                y: root.valueY(root.hoverPoint?.watts ?? 0) - plot.y - height / 2
                width: Theme.spacingS
                height: width
                radius: width / 2
                color: root.kindColor(root.hoverPoint?.direction ?? "")
            }

            MouseArea {
                id: hoverArea
                anchors.fill: parent
                enabled: root.hoverable
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
            }
        }
    }

    // Round local times, and "now" at the end, as in DMS's chart.
    Item {
        id: timeLabels
        visible: root.timeAxis
        anchors.bottom: parent.bottom
        width: plot.width
        height: tickMetrics.implicitHeight

        readonly property real step: P.timeTickStep(root.span, width, tickMetrics.implicitWidth + Theme.spacingL)
        readonly property var ticks: P.timeTicks(root.rangeStart, root.rangeEnd, step, -new Date(root.rangeEnd).getTimezoneOffset() * 60000)

        StyledText {
            id: tickMetrics
            visible: false
            text: new Date(2000, 0, 1, 12).toLocaleTimeString(I18n.locale(), root.timeFormat)
            font.pixelSize: Theme.fontSizeSmall
        }

        StyledText {
            id: nowLabel
            anchors.right: parent.right
            text: I18n.trFor("batteryPower", "now")
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.onSurfaceVariant
        }

        Repeater {
            model: root.timeAxis ? timeLabels.ticks : []

            StyledText {
                required property real modelData
                x: root.timeX(modelData) - width / 2
                visible: x >= 0 && x + width <= nowLabel.x - Theme.spacingS
                text: new Date(modelData).toLocaleTimeString(I18n.locale(), root.timeFormat)
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.onSurfaceVariant
            }
        }
    }
}
