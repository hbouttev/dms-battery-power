import QtQuick
import qs.Common
import qs.DCommon.Widgets
import "logic/Power.js" as P

// The power over time, laid out like DMS's battery history chart (Settings, Battery): from 0
// to a round scale with lines and labels at the top, the half and 0, and straight segments.
// The line is the power drawn from the battery; charging and plugged-in stretches are bands
// behind it, so a 60 W charge does not flatten a few watts of use. With no discharge in view,
// the line shows the charge instead. Optionally a time axis, a hover point (hoverPoint, shown
// by the parent), and panning (panned).
Item {
    id: root

    // P.ChartPoint[], oldest first
    property var points: []
    property real rangeStart: 0
    property real rangeEnd: 1
    // Longer without a reading is drawn as a hole.
    property real maxGapMs: 60000
    // The same for plugged-in stretches, which UPower records once.
    property real maxIdleGapMs: maxGapMs
    property bool timeAxis: false
    property bool showNow: true
    property bool hoverable: false
    property bool pannable: false

    // Dragging or scrolling sideways: how far the window should move, in ms.
    signal panned(real deltaMs)

    readonly property PowerTexts texts: PowerTexts {}
    // What is drawn, worked out once all the inputs have changed (set by updateView, not a
    // binding): switching the range changes them one after the other, and drawing each state
    // in between (such as the new start with the old end, which can span days) would rebuild
    // the chart several times.
    property var view: ({
            points: [],
            start: 0,
            end: 1,
            maxGapMs: 60000,
            bandsMode: false,
            bands: [],
            segments: [],
            scaleMax: 1
        })
    readonly property var shownPoints: view.points
    readonly property bool bandsMode: view.bandsMode
    readonly property var bands: view.bands
    // The kinds of band in view, for the parent's legend.
    readonly property var bandKinds: ["charging", "idle"].filter(kind => bands.some(band => band.kind === kind))
    readonly property var segments: view.segments
    readonly property real scaleMax: view.scaleMax
    readonly property real viewStart: view.start
    readonly property real viewEnd: view.end
    readonly property real span: Math.max(1, viewEnd - viewStart)
    readonly property string timeFormat: SettingsData.use24HourClock !== false ? "HH:mm" : "h:mm AP"
    // The reading nearest the pointer, within a gap's reach (real readings only, not the
    // points added on the edges).
    readonly property var hoverPoint: {
        if (!hoverArea.containsMouse || hoverArea.pressed)
            return null;
        const t = viewStart + hoverArea.mouseX / Math.max(1, plot.width) * span;
        let best = null;
        for (const p of shownPoints) {
            if (p.edge)
                continue;
            if (best === null || Math.abs(p.t - t) < Math.abs(best.t - t))
                best = p;
        }
        return best !== null && Math.abs(best.t - t) <= view.maxGapMs ? best : null;
    }
    // Whether the hover point sits on the line (a charge shown as a band does not).
    readonly property bool hoverOnLine: hoverPoint !== null && (!bandsMode || hoverPoint.direction === "discharging")

    function makeView() {
        const shown = P.clipToRange(points, rangeStart, rangeEnd, maxGapMs, maxIdleGapMs);
        const bandsMode = shown.some(p => p.direction === "discharging");
        const scaleMax = P.chartScale(P.chartPeak(bandsMode ? shown.filter(p => p.direction === "discharging") : shown));
        const segments = bandsMode ? P.chartSegments(shown, maxGapMs, false).filter(s => s.kind === "discharging") : P.chartSegments(shown, maxGapMs);
        return {
            points: shown,
            start: rangeStart,
            end: rangeEnd,
            maxGapMs: maxGapMs,
            bandsMode: bandsMode,
            bands: bandsMode ? P.chartBands(shown, maxGapMs, maxIdleGapMs) : [],
            // Each line carries its frame, so a line about to be replaced is not redrawn
            // for the new one.
            segments: segments.map(s => Object.assign({
                    start: rangeStart,
                    end: rangeEnd,
                    scaleMax: scaleMax
                }, s)),
            scaleMax: scaleMax
        };
    }

    function updateView() {
        view = makeView();
    }

    Component.onCompleted: updateView()

    onPointsChanged: Qt.callLater(updateView)
    onRangeStartChanged: Qt.callLater(updateView)
    onRangeEndChanged: Qt.callLater(updateView)
    onMaxGapMsChanged: Qt.callLater(updateView)
    onMaxIdleGapMsChanged: Qt.callLater(updateView)

    function bandColor(kind) {
        return kind === "charging" ? Theme.withAlpha(Theme.tertiary, 0.28) : Theme.withAlpha(Theme.outline, 0.3);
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
        return (t - viewStart) / span * plot.width;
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
                model: root.bands

                Rectangle {
                    required property var modelData
                    x: root.timeX(modelData.start)
                    width: Math.max(Theme.dividerWidth, root.timeX(modelData.end) - x)
                    height: parent.height
                    color: root.bandColor(modelData.kind)
                }
            }

            Repeater {
                model: root.segments

                DSparkline {
                    required property var modelData
                    anchors.fill: parent
                    values: modelData.values
                    xValues: modelData.times
                    minimumX: modelData.start
                    maximumX: modelData.end
                    minimum: 0
                    maximum: modelData.scaleMax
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
                visible: root.hoverOnLine
                x: root.timeX(root.hoverPoint?.t ?? 0) - width / 2
                y: root.valueY(root.hoverPoint?.watts ?? 0) - plot.y - height / 2
                width: Theme.spacingS
                height: width
                radius: width / 2
                color: root.kindColor(root.hoverPoint?.direction ?? "")
            }

            MouseArea {
                id: hoverArea

                property real lastX: 0

                anchors.fill: parent
                enabled: root.hoverable || root.pannable
                hoverEnabled: root.hoverable
                acceptedButtons: root.pannable ? Qt.LeftButton : Qt.NoButton
                cursorShape: root.pannable ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.ArrowCursor
                onPressed: mouse => lastX = mouse.x
                onPositionChanged: mouse => {
                    if (!pressed)
                        return;
                    root.panned(-(mouse.x - lastX) / Math.max(1, width) * root.span);
                    lastX = mouse.x;
                }
                // Sideways scrolling pans; up and down scroll the page.
                onWheel: wheel => {
                    const dx = wheel.pixelDelta.x !== 0 ? wheel.pixelDelta.x : wheel.angleDelta.x / 120 * width / 10;
                    if (!root.pannable || Math.abs(wheel.angleDelta.x) <= Math.abs(wheel.angleDelta.y)) {
                        wheel.accepted = false;
                        return;
                    }
                    root.panned(-dx / Math.max(1, width) * root.span);
                }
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

        // From the view alone: its start, end and span, read apart, could change one by one.
        readonly property var ticks: {
            const view = root.view;
            const step = P.timeTickStep(Math.max(1, view.end - view.start), width, tickMetrics.implicitWidth + Theme.spacingL);
            return P.timeTicks(view.start, view.end, step, -new Date(view.end).getTimezoneOffset() * 60000);
        }

        StyledText {
            id: tickMetrics
            visible: false
            text: new Date(2000, 0, 1, 12).toLocaleTimeString(I18n.locale(), root.timeFormat)
            font.pixelSize: Theme.fontSizeSmall
        }

        StyledText {
            id: nowLabel
            anchors.right: parent.right
            visible: root.showNow
            text: I18n.trFor("batteryPower", "now")
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.onSurfaceVariant
        }

        Repeater {
            model: root.timeAxis ? timeLabels.ticks : []

            StyledText {
                required property real modelData
                x: root.timeX(modelData) - width / 2
                visible: x >= 0 && x + width <= (nowLabel.visible ? nowLabel.x - Theme.spacingS : timeLabels.width)
                text: new Date(modelData).toLocaleTimeString(I18n.locale(), root.timeFormat)
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.onSurfaceVariant
            }
        }
    }
}
