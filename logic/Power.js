.pragma library

// Pure helpers shared by the daemon and the views. No QML or Quickshell APIs here, so
// tests/run.mjs can load this file under Node.
//
// No user-facing wording either: functions return codes and numbers, and PowerTexts.qml turns
// them into translatable text (I18n.trFor only works, and is only extracted, in QML).
//
// Types are written as JSDoc for editors and `tsc --checkJs`; QML ignores them.

// ---- Types ------------------------------------------------------------------------

/**
 * Which way power flows through the battery:
 * - "discharging": the battery powers the laptop;
 * - "charging": the charger fills the battery;
 * - "idle": plugged in, nothing flows (full, or held at a charge limit);
 * - "unknown": no usable reading.
 * @typedef {"discharging" | "charging" | "idle" | "unknown"} Direction
 */

/**
 * Raw contents of one battery's sysfs files; null when a file is missing or unreadable.
 * @typedef {object} RawFiles
 * @property {string | null} powerNow   power_now, in µW
 * @property {string | null} currentNow current_now, in µA
 * @property {string | null} voltageNow voltage_now, in µV
 * @property {string | null} status     status, e.g. "Discharging"
 */

/**
 * One battery's reading.
 * @typedef {object} BatteryReading
 * @property {string} name          sysfs name, e.g. "BAT0"
 * @property {Direction} direction
 * @property {number | null} watts  magnitude; null when unreadable
 * @property {number | null} volts
 * @property {number | null} amps
 * @property {"power" | "current" | "none"} method power_now, or current_now × voltage_now
 */

/**
 * All batteries combined.
 * @typedef {object} Sample
 * @property {boolean} available    false when a battery could not be read
 * @property {Direction} direction
 * @property {number | null} watts  magnitude
 * @property {number | null} signedWatts positive while charging, negative while discharging
 * @property {number | null} volts  only with a single battery
 * @property {number | null} amps   only with a single battery
 */

/**
 * A point of the power history.
 * @typedef {object} HistoryPoint
 * @property {number} t      time, ms since the epoch
 * @property {Direction} direction
 * @property {number} watts  magnitude
 */

/**
 * Summary of the recent history in one direction.
 * @typedef {object} WindowStats
 * @property {Direction} direction
 * @property {number} count
 * @property {number} average
 * @property {number} peak
 * @property {number} lowest
 * @property {number} since   time of the oldest point, ms
 * @property {boolean} switched whether the run starts at a plug or unplug seen in the history
 * @property {number[]} times
 * @property {number[]} values
 */

/**
 * What the power part of the bar pill shows:
 * - "value": an icon and the reading;
 * - "plug": only a plug icon (plugged in, nothing to read, nothing else in the pill);
 * - "none": nothing (the battery indicator already says it is plugged in);
 * - "unavailable": an icon and a dash.
 * @typedef {"value" | "plug" | "none" | "unavailable"} PowerSegment
 */

/** @typedef {"auto" | "0" | "1" | "2"} Decimals */
/** @typedef {"charging" | "both" | "none"} SignMode */
/** @typedef {"panel" | "battery" | "profile" | "processes" | "settings" | "none"} ClickAction */

// ---- Constants --------------------------------------------------------------------

const SYSFS_ROOT = "/sys/class/power_supply";

const DEFAULT_INTERVAL_SECONDS = 5;
const MIN_INTERVAL_SECONDS = 1;
const MAX_INTERVAL_SECONDS = 30;

/** Readings averaged in the bar, as offered in the settings. */
const AVERAGE_CHOICES = [1, 3, 6, 12];

/** How far back the popout's chart and statistics go. */
const HISTORY_WINDOW_MS = 10 * 60 * 1000;

/** Below this, a battery that says it is charging is treated as idle, like DMS does. */
const IDLE_WATTS = 0.05;

/** Readings above this are a driver reporting garbage, not a laptop. */
const MAX_PLAUSIBLE_WATTS = 1000;

/** @type {ClickAction[]} */
const CLICK_ACTIONS = ["panel", "battery", "profile", "processes", "settings", "none"];

const BATTERY_STYLES = ["none", "icon", "solid", "outline", "ring", "duo"];

const MINUS = "−";

// ---- Settings ---------------------------------------------------------------------

/**
 * @param {unknown} value
 * @returns {number} seconds between readings
 */
function normalizeInterval(value) {
    const n = Math.round(Number(value));
    if (!isFinite(n))
        return DEFAULT_INTERVAL_SECONDS;
    return Math.min(MAX_INTERVAL_SECONDS, Math.max(MIN_INTERVAL_SECONDS, n));
}

/**
 * @param {unknown} value
 * @returns {number} readings averaged in the bar, 1 for none
 */
function normalizeAverage(value) {
    const n = Number(value);
    return AVERAGE_CHOICES.includes(n) ? n : 1;
}

/**
 * @param {unknown} value
 * @param {ClickAction} fallback
 * @returns {ClickAction}
 */
function normalizeClick(value, fallback) {
    return CLICK_ACTIONS.find(a => a === value) ?? fallback;
}

/**
 * @param {unknown} value
 * @returns {string} one of BATTERY_STYLES
 */
function normalizeBatteryStyle(value) {
    return BATTERY_STYLES.find(s => s === value) ?? "none";
}

/**
 * @param {unknown} value
 * @returns {Decimals}
 */
function normalizeDecimals(value) {
    const text = String(value);
    return text === "0" || text === "1" || text === "2" ? text : "auto";
}

/**
 * @param {unknown} value
 * @returns {SignMode}
 */
function normalizeSignMode(value) {
    return value === "both" || value === "none" ? value : "charging";
}

// ---- Reading sysfs ----------------------------------------------------------------

/**
 * Directory of a battery under /sys/class/power_supply, from UPower's native path: usually
 * the bare name ("BAT0"), on some systems the full sysfs path.
 * @param {unknown} nativePath
 * @returns {string} empty when the path is not a power supply directory
 */
function supplyDirectory(nativePath) {
    const path = typeof nativePath === "string" ? nativePath.trim() : "";
    if (/^[A-Za-z0-9_.:-]+$/.test(path) && path !== "." && path !== "..")
        return `${SYSFS_ROOT}/${path}`;
    if (/^\/sys\/[A-Za-z0-9_.:/-]+$/.test(path) && !path.split("/").includes(".."))
        return path.replace(/\/+$/, "");
    return "";
}

/**
 * Integer contents of a sysfs attribute.
 * @param {string | null | undefined} text
 * @returns {number | null}
 */
function parseInteger(text) {
    const value = (text ?? "").trim();
    return /^-?\d+$/.test(value) ? Number(value) : null;
}

/**
 * @param {string | null | undefined} status contents of the status file
 * @param {number | null} watts magnitude
 * @param {boolean} pluggedIn whether the laptop runs on AC, as UPower says
 * @returns {Direction}
 */
function directionOf(status, watts, pluggedIn) {
    switch ((status ?? "").trim()) {
    case "Discharging":
        return "discharging";
    case "Charging":
        return watts !== null && watts < IDLE_WATTS ? "idle" : "charging";
    case "Not charging":
    case "Full":
        return "idle";
    }
    // "Unknown", or no status file: guess from the charger.
    if (watts === null)
        return "unknown";
    if (!pluggedIn)
        return "discharging";
    return watts < IDLE_WATTS ? "idle" : "charging";
}

/**
 * One battery's power, from power_now when the driver has it, otherwise current_now times
 * the live voltage_now. Magnitudes only: drivers disagree on the sign, the status file says
 * which way it flows.
 * @param {string} name
 * @param {RawFiles} files
 * @param {boolean} pluggedIn
 * @returns {BatteryReading}
 */
function readBattery(name, files, pluggedIn) {
    const microWatts = parseInteger(files.powerNow);
    const microAmps = parseInteger(files.currentNow);
    const microVolts = parseInteger(files.voltageNow);
    const volts = microVolts !== null ? Math.abs(microVolts) / 1e6 : null;
    const amps = microAmps !== null ? Math.abs(microAmps) / 1e6 : null;

    /** @type {number | null} */
    let watts = null;
    /** @type {"power" | "current" | "none"} */
    let method = "none";
    if (microWatts !== null) {
        watts = Math.abs(microWatts) / 1e6;
        method = "power";
    } else if (amps !== null && volts !== null) {
        watts = amps * volts;
        method = "current";
    }
    if (watts !== null && (!isFinite(watts) || watts > MAX_PLAUSIBLE_WATTS)) {
        watts = null;
        method = "none";
    }
    return {
        name,
        direction: directionOf(files.status, watts, pluggedIn),
        watts,
        volts,
        amps,
        method
    };
}

/**
 * @typedef {object} DetailFiles
 * @property {string | null} temp       temp, in tenths of a degree Celsius
 * @property {string | null} cycleCount cycle_count
 * @property {string | null} [voltageNow] voltage_now, in µV (batteries read from power_now)
 * @property {string | null} [currentNow] current_now, in µA (batteries read from power_now)
 */

/**
 * @typedef {object} BatteryDetails
 * @property {number | null} celsius temperature, when the driver reports it
 * @property {number | null} cycles  charge cycles, when the driver counts them
 * @property {number | null} volts   for batteries whose regular reads skip it
 * @property {number | null} amps    for batteries whose regular reads skip it
 */

/**
 * A battery's temperature and charge cycles, read for the popout only. Drivers report 0 when
 * they do not measure these.
 * @param {DetailFiles} files
 * @returns {BatteryDetails}
 */
function readDetails(files) {
    const tenths = parseInteger(files.temp);
    const cycles = parseInteger(files.cycleCount);
    const microVolts = parseInteger(files.voltageNow);
    const microAmps = parseInteger(files.currentNow);
    return {
        celsius: tenths !== null && tenths !== 0 && Math.abs(tenths) < 1500 ? tenths / 10 : null,
        cycles: cycles !== null && cycles > 0 ? cycles : null,
        volts: microVolts !== null ? Math.abs(microVolts) / 1e6 : null,
        amps: microAmps !== null ? Math.abs(microAmps) / 1e6 : null
    };
}

/**
 * Combines the batteries. One unreadable battery makes the whole sample unavailable rather
 * than showing a partial sum.
 * @param {BatteryReading[]} readings
 * @returns {Sample}
 */
function combine(readings) {
    if (readings.length === 0 || readings.some(r => r.watts === null || r.direction === "unknown"))
        return unavailableSample();

    let signed = 0;
    for (const r of readings) {
        const w = /** @type {number} */ (r.watts);
        if (r.direction === "charging")
            signed += w;
        else if (r.direction === "discharging")
            signed -= w;
    }

    /** @type {Direction} */
    let direction;
    if (signed > IDLE_WATTS)
        direction = "charging";
    else if (signed < -IDLE_WATTS || readings.some(r => r.direction === "discharging"))
        direction = "discharging";
    else
        direction = "idle";

    const single = readings.length === 1 ? readings[0] : null;
    return {
        available: true,
        direction,
        watts: direction === "idle" ? 0 : Math.abs(signed),
        signedWatts: direction === "idle" ? 0 : signed,
        volts: single ? single.volts : null,
        amps: single ? single.amps : null
    };
}

/**
 * A sample from UPower's charge rate, for batteries whose sysfs files cannot be read.
 * @param {number} signedRate BatteryService.signedChangeRate: + charging, − discharging
 * @param {boolean} hasBattery
 * @param {boolean} pluggedIn
 * @returns {Sample}
 */
function sampleFromRate(signedRate, hasBattery, pluggedIn) {
    if (!hasBattery || !isFinite(signedRate))
        return unavailableSample();
    const watts = Math.abs(signedRate);
    /** @type {Direction} */
    let direction = "idle";
    if (signedRate > 0)
        direction = "charging";
    else if (signedRate < 0 || !pluggedIn)
        direction = "discharging";
    return {
        available: true,
        direction,
        watts,
        signedWatts: direction === "charging" ? watts : -watts,
        volts: null,
        amps: null
    };
}

/** @returns {Sample} */
function unavailableSample() {
    return {
        available: false,
        direction: "unknown",
        watts: null,
        signedWatts: null,
        volts: null,
        amps: null
    };
}

// ---- History ----------------------------------------------------------------------

/**
 * Appends a sample and drops points older than the window.
 * @param {HistoryPoint[]} history
 * @param {Sample} sample
 * @param {number} now
 * @returns {HistoryPoint[]} a new array
 */
function appendHistory(history, sample, now) {
    const kept = history.filter(p => now - p.t <= HISTORY_WINDOW_MS && p.t <= now);
    if (sample.available && sample.watts !== null)
        kept.push({
            t: now,
            direction: sample.direction,
            watts: sample.watts
        });
    return kept;
}

/**
 * The latest run of points in the same direction, inside the window: since the laptop was
 * last plugged in or unplugged, at most ten minutes back.
 * @param {HistoryPoint[]} history
 * @param {number} now
 * @returns {WindowStats | null} null when the latest point is idle or there is none
 */
function recentStats(history, now) {
    const last = history[history.length - 1];
    if (!last || (last.direction !== "charging" && last.direction !== "discharging"))
        return null;

    /** @type {HistoryPoint[]} */
    const run = [];
    let switched = false;
    for (let i = history.length - 1; i >= 0; i--) {
        const p = history[i];
        if (now - p.t > HISTORY_WINDOW_MS)
            break;
        if (p.direction !== last.direction) {
            switched = true;
            break;
        }
        run.unshift(p);
    }
    const values = run.map(p => p.watts);
    return {
        direction: last.direction,
        count: run.length,
        average: values.reduce((sum, v) => sum + v, 0) / values.length,
        peak: Math.max(...values),
        lowest: Math.min(...values),
        since: run[0].t,
        switched,
        times: run.map(p => p.t),
        values
    };
}

/**
 * Mean of the last `count` readings in the current direction, so a plug or unplug event
 * shows at once instead of being averaged away.
 * @param {HistoryPoint[]} history
 * @param {number} count
 * @returns {number | null}
 */
function averageOfLast(history, count) {
    const last = history[history.length - 1];
    if (!last)
        return null;
    let sum = 0;
    let n = 0;
    for (let i = history.length - 1; i >= 0 && n < count; i--) {
        if (history[i].direction !== last.direction)
            break;
        sum += history[i].watts;
        n++;
    }
    return sum / n;
}

// ---- Display ----------------------------------------------------------------------

/**
 * What the power part of the pill shows. When there is no number, a plug says the charger is
 * connected, with every battery style. Only a hidden charge rate leaves nothing beside a
 * battery, which shows the charge itself.
 * @param {Sample} sample
 * @param {boolean} hideWhileCharging
 * @param {boolean} batteryShown whether the pill also shows the battery indicator
 * @returns {PowerSegment}
 */
function powerSegment(sample, hideWhileCharging, batteryShown) {
    if (!sample.available)
        return "unavailable";
    if (sample.direction === "discharging" || (sample.direction === "charging" && !hideWhileCharging))
        return "value";
    if (sample.direction === "charging" && batteryShown)
        return "none";
    return "plug";
}

/**
 * Whether the charger is shown as a plug rather than a bolt: when nothing flows through the
 * battery, and when the laptop runs on the battery although plugged in (above a charge limit).
 * @param {Direction} direction
 * @param {boolean} pluggedIn
 * @returns {boolean}
 */
function usesPlugIcon(direction, pluggedIn) {
    return direction === "idle" || (direction === "discharging" && pluggedIn);
}

/**
 * Whether DMS's estimated time fits the live reading. DMS keeps its averaged rate when the
 * charge stops at a limit, and would show a time while nothing flows.
 * @param {Direction} direction
 * @param {boolean} isCharging BatteryService.isCharging
 * @returns {boolean}
 */
function showsTime(direction, isCharging) {
    return isCharging ? direction === "charging" : direction === "discharging";
}

/**
 * The top of the chart's scale: a round number just above the peak (1, 1.5, 2, 3, 4, 5, 6 or 8
 * times a power of ten), so the line stays high in the chart and the scale is easy to read.
 * @param {number} peak
 * @returns {number}
 */
function chartScale(peak) {
    // At least 0.2 W, so the half label stays round.
    const target = Math.max(peak, 0.15) * 1.05;
    const magnitude = Math.pow(10, Math.floor(Math.log10(target)));
    for (const step of [1, 1.5, 2, 3, 4, 5, 6, 8, 10]) {
        if (step * magnitude >= target)
            return Math.round(step * magnitude * 1000) / 1000;
    }
    return 10 * magnitude;
}

/**
 * @typedef {object} ChartPoint
 * @property {number} t      time, ms since the epoch
 * @property {number} watts  magnitude
 * @property {Direction} direction
 * @property {boolean} [edge] added on a window's edge by clipToRange, not a reading
 */

/**
 * @typedef {object} ChartSegment
 * @property {"charging" | "discharging" | "idle"} kind
 * @property {number[]} times
 * @property {number[]} values
 */

/**
 * Splits the points into lines: a new line where the direction changes and where readings are
 * missing (left as a hole). With join, a new direction's line starts at the previous point, so
 * the chart has no hole there.
 * @param {ChartPoint[]} points oldest first
 * @param {number} maxGapMs longer without a point is a hole
 * @param {boolean} [join] default true
 * @returns {ChartSegment[]}
 */
function chartSegments(points, maxGapMs, join) {
    /** @type {ChartSegment[]} */
    const segments = [];
    /** @type {ChartSegment | null} */
    let current = null;
    /** @type {ChartPoint | null} */
    let previous = null;
    for (const p of points) {
        /** @type {"charging" | "discharging" | "idle"} */
        const kind = p.direction === "charging" || p.direction === "discharging" ? p.direction : "idle";
        const gap = previous !== null && p.t - previous.t > maxGapMs;
        if (current === null || gap || current.kind !== kind) {
            current = {
                kind,
                times: [],
                values: []
            };
            if (previous !== null && !gap && join !== false) {
                current.times.push(previous.t);
                current.values.push(previous.watts);
            }
            segments.push(current);
        }
        current.times.push(p.t);
        current.values.push(p.watts);
        previous = p;
    }
    return segments;
}

/**
 * @typedef {object} ChartBand
 * @property {"charging" | "idle"} kind
 * @property {number} start ms
 * @property {number} end   ms
 */

/**
 * The stretches where the laptop charged or sat plugged in without charging, drawn behind the
 * line of the power drawn from the battery. Each one runs to the next reading.
 * @param {ChartPoint[]} points oldest first
 * @param {number} maxGapMs longer without a point ends a stretch
 * @param {number} [maxIdleGapMs] the same for plugged-in stretches, which UPower records once
 *   and not again until something changes; default maxGapMs
 * @returns {ChartBand[]}
 */
function chartBands(points, maxGapMs, maxIdleGapMs) {
    /** @type {ChartBand[]} */
    const bands = [];
    /** @type {ChartBand | null} */
    let band = null;
    for (let i = 0; i < points.length; i++) {
        const p = points[i];
        if (p.direction === "discharging") {
            band = null;
            continue;
        }
        /** @type {"charging" | "idle"} */
        const kind = p.direction === "charging" ? "charging" : "idle";
        const reach = kind === "idle" ? Math.max(maxGapMs, maxIdleGapMs ?? 0) : maxGapMs;
        if (band === null || band.kind !== kind || p.t - band.end > reach) {
            band = {
                kind,
                start: p.t,
                end: p.t
            };
            bands.push(band);
        }
        const next = points[i + 1];
        band.end = next && next.t - p.t <= reach ? next.t : p.t;
    }
    return bands;
}

/**
 * The points inside a window, with points added on its edges where the line crosses them, so
 * the line reaches the edges instead of stopping at the first and last reading inside. Across
 * a change of direction, the edge point keeps the inside reading's value.
 * @param {ChartPoint[]} points oldest first
 * @param {number} start ms
 * @param {number} end ms
 * @param {number} maxGapMs
 * @param {number} [maxIdleGapMs] the same after a plugged-in reading (see chartBands)
 * @returns {ChartPoint[]}
 */
function clipToRange(points, start, end, maxGapMs, maxIdleGapMs) {
    // The first point inside, by bisection: a week of UPower's history is 20 000 points.
    let lo = 0;
    let hi = points.length;
    while (lo < hi) {
        const mid = (lo + hi) >> 1;
        if (points[mid].t < start)
            lo = mid + 1;
        else
            hi = mid;
    }
    /** @type {ChartPoint | null} */
    const before = lo > 0 ? points[lo - 1] : null;
    /** @type {ChartPoint[]} */
    const inside = [];
    let i = lo;
    for (; i < points.length && points[i].t <= end; i++)
        inside.push(points[i]);
    /** @type {ChartPoint | null} */
    const after = i < points.length ? points[i] : null;
    /**
     * @param {ChartPoint} outer
     * @param {ChartPoint} inner
     * @param {number} t
     * @returns {ChartPoint}
     */
    const edge = (outer, inner, t) => ({
        t,
        watts: outer.direction === inner.direction ? outer.watts + (inner.watts - outer.watts) * (t - outer.t) / (inner.t - outer.t) : inner.watts,
        direction: inner.direction,
        edge: true
    });
    /**
     * @param {ChartPoint} from the earlier of two readings
     * @returns {number}
     */
    const reach = from => from.direction === "idle" ? Math.max(maxGapMs, maxIdleGapMs ?? 0) : maxGapMs;
    if (inside.length === 0) {
        if (!before || !after || after.t - before.t > reach(before))
            return [];
        // Across a change of direction, the earlier reading holds until the window's end.
        if (before.direction !== after.direction)
            return [start, end].map(t => ({
                    t,
                    watts: before.watts,
                    direction: before.direction,
                    edge: true
                }));
        return [edge(before, after, start), edge(before, after, end)];
    }
    const first = inside[0];
    const last = inside[inside.length - 1];
    if (before && first.t > start && first.t - before.t <= reach(before))
        inside.unshift(edge(before, first, start));
    if (after && last.t < end && after.t - last.t <= reach(last))
        inside.push(edge(after, last, end));
    return inside;
}

/**
 * Adds a recent fetch of UPower's history to the one already loaded: the recent points
 * replace those from their first time on, and points older than start are dropped.
 * @param {ChartPoint[]} history oldest first
 * @param {ChartPoint[]} recent oldest first
 * @param {number} start ms
 * @returns {ChartPoint[]}
 */
function mergeHistory(history, recent, start) {
    const cut = recent.length > 0 ? recent[0].t : Infinity;
    return history.filter(p => p.t >= start && p.t < cut).concat(recent.filter(p => p.t >= start));
}

/**
 * @param {ChartPoint[]} points
 * @returns {number}
 */
function chartPeak(points) {
    let peak = 0;
    for (const p of points)
        peak = Math.max(peak, p.watts);
    return peak;
}

/**
 * The time between two labels of the chart's time axis: the shortest round step that leaves
 * room for a label.
 * @param {number} spanMs the time the chart covers
 * @param {number} widthPx the chart's width
 * @param {number} labelPx room one label needs
 * @returns {number} ms
 */
function timeTickStep(spanMs, widthPx, labelPx) {
    const minutes = [1, 2, 5, 10, 15, 30, 60, 120, 180, 360, 720, 1440];
    for (const m of minutes) {
        if (m * 60000 / Math.max(spanMs, 1) * widthPx >= labelPx)
            return m * 60000;
    }
    return 1440 * 60000;
}

/**
 * The times of the axis labels, on round local times.
 * @param {number} start ms
 * @param {number} end ms
 * @param {number} stepMs
 * @param {number} offsetMs the local time zone's offset from UTC
 * @returns {number[]}
 */
function timeTicks(start, end, stepMs, offsetMs) {
    const ticks = [];
    for (let t = Math.ceil((start + offsetMs) / stepMs) * stepMs - offsetMs; t <= end; t += stepMs)
        ticks.push(t);
    return ticks;
}

/**
 * The D-Bus object path UPower gives a battery: its sysfs name, with anything but letters,
 * digits and underscores replaced by underscores.
 * @param {unknown} nativePath
 * @returns {string} "" when there is no name
 */
function upowerObjectPath(nativePath) {
    const name = typeof nativePath === "string" ? nativePath.split("/").filter(part => part !== "").pop() ?? "" : "";
    return name ? `/org/freedesktop/UPower/devices/battery_${name.replace(/[^A-Za-z0-9_]/g, "_")}` : "";
}

/**
 * The rate history from UPower's GetHistory, as gdbus prints it:
 * ([(uint32 1794616627, 4.47, uint32 0), (1794616597, 3.59, 2), ...],), newest first. States
 * are UPower's: 1 charging, 2 discharging, 0 unknown (the newest point), others idle.
 * @param {string} text
 * @returns {ChartPoint[]} oldest first
 */
function parseUPowerHistory(text) {
    const entries = [];
    // exec in a loop: QML's JavaScript engine has no String.prototype.matchAll.
    const pattern = /\((?:uint32 )?(\d+), ([-+\d.eE]+), (?:uint32 )?(\d+)\)/g;
    const source = String(text);
    for (let m = pattern.exec(source); m !== null; m = pattern.exec(source)) {
        const watts = Number(m[2]);
        if (isFinite(watts))
            entries.push({
                t: Number(m[1]) * 1000,
                watts: Math.abs(watts),
                state: Number(m[3])
            });
    }
    entries.sort((a, b) => a.t - b.t);
    /** @type {ChartPoint[]} */
    const points = [];
    /** @type {Direction} */
    let direction = "idle";
    for (const e of entries) {
        if (e.state === 1)
            direction = "charging";
        else if (e.state === 2)
            direction = "discharging";
        else if (e.state !== 0)
            direction = "idle";
        points.push({
            t: e.t,
            watts: e.watts,
            direction
        });
    }
    return points;
}

/**
 * @param {number} watts magnitude
 * @param {Decimals} decimals
 * @returns {number} digits after the decimal point
 */
function decimalsFor(watts, decimals) {
    if (decimals === "auto")
        return watts >= 9.95 ? 0 : 1;
    return Number(decimals);
}

/**
 * @param {Direction} direction
 * @param {SignMode} mode
 * @returns {string}
 */
function signFor(direction, mode) {
    if (mode === "none")
        return "";
    if (direction === "charging")
        return "+";
    return direction === "discharging" && mode === "both" ? MINUS : "";
}

/**
 * Formats a power reading, e.g. "8.4W" or "+45 W".
 * @param {number} watts magnitude
 * @param {object} options
 * @param {Decimals} options.decimals
 * @param {string} [options.sign]
 * @param {string} [options.decimalPoint] the locale's decimal separator
 * @param {boolean} [options.space] a space before the unit
 * @returns {string}
 */
function formatWatts(watts, { decimals, sign = "", decimalPoint = ".", space = false }) {
    const digits = decimalsFor(watts, decimals);
    const number = watts.toFixed(digits).replace(".", decimalPoint);
    return `${sign}${number}${space ? " " : ""}W`;
}

/**
 * The same text with at least two integer digits, for NumericText's reserveText: the pill
 * keeps its width from 0 to 99 W instead of growing at 10 W.
 * @param {string} text from formatWatts
 * @returns {string}
 */
function reserveTwoDigits(text) {
    return text.replace(/^(\D*)(\d)(?!\d)/, (_, sign, digit) => `${sign}0${digit}`);
}

/**
 * The bar pill's own short time format, as DMS's battery pill does in vertical bars:
 * "2h 41m" becomes "02\n41".
 * @param {number} seconds
 * @returns {string}
 */
function verticalDuration(seconds) {
    const hours = Math.floor(seconds / 3600);
    const minutes = Math.floor((seconds % 3600) / 60);
    // No padStart: QML's JavaScript engine is older than ES2017.
    const pad = (/** @type {number} */ n) => (n < 10 ? "0" : "") + n;
    return `${pad(hours)}\n${pad(minutes)}`;
}
