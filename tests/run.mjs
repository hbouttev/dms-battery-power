// Tests for logic/Power.js. Run: node tests/run.mjs
// The logic file is a QML ".pragma library" script; it is loaded here without QML.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";

const root = fileURLToPath(new URL("..", import.meta.url));
const src = readFileSync(join(root, "logic/Power.js"), "utf8").replace(/^\.pragma library\s*$/m, "");
const names = [...src.matchAll(/^(?:function|const|let|var)\s+([A-Za-z_]\w*)/gm)].map(m => m[1]);
const P = new Function(`${src}\nreturn { ${names.join(", ")} };`)();

let failed = 0;
function test(name, fn) {
    try {
        fn();
        console.log("ok  ", name);
    } catch (e) {
        failed++;
        console.log("FAIL", name);
        console.log(e.stack);
    }
}

const files = (over = {}) => ({ powerNow: null, currentNow: null, voltageNow: null, status: null, ...over });
const close = (actual, expected, eps = 1e-9) => assert.ok(Math.abs(actual - expected) < eps, `${actual} != ${expected}`);

// ---- Settings ---------------------------------------------------------------------

test("normalizes settings", () => {
    assert.equal(P.normalizeInterval(undefined), 5);
    assert.equal(P.normalizeInterval("abc"), 5);
    assert.equal(P.normalizeInterval(0), 1);
    assert.equal(P.normalizeInterval(2.4), 2);
    assert.equal(P.normalizeInterval(120), 30);
    assert.equal(P.normalizeAverage("6"), 6);
    assert.equal(P.normalizeAverage("5"), 1);
    assert.equal(P.normalizeClick("battery", "panel"), "battery");
    assert.equal(P.normalizeClick("rm -rf", "panel"), "panel");
    assert.equal(P.normalizeBatteryStyle("ring"), "ring");
    assert.equal(P.normalizeBatteryStyle(undefined), "none");
    assert.equal(P.normalizeDecimals(2), "2");
    assert.equal(P.normalizeDecimals("3"), "auto");
    assert.equal(P.normalizeSignMode("both"), "both");
    assert.equal(P.normalizeSignMode(""), "charging");
});

// ---- sysfs ------------------------------------------------------------------------

test("maps UPower native paths to sysfs directories", () => {
    assert.equal(P.supplyDirectory("BAT0"), "/sys/class/power_supply/BAT0");
    assert.equal(P.supplyDirectory("macsmc-battery"), "/sys/class/power_supply/macsmc-battery");
    assert.equal(P.supplyDirectory("/sys/devices/LNXSYSTM:00/PNP0C0A:00/power_supply/BAT0/"), "/sys/devices/LNXSYSTM:00/PNP0C0A:00/power_supply/BAT0");
    for (const bad of ["", "..", "../etc", "/etc/passwd", "/sys/../etc", "BAT0; rm", null, 42])
        assert.equal(P.supplyDirectory(bad), "", String(bad));
});

test("parses sysfs integers", () => {
    assert.equal(P.parseInteger("306000\n"), 306000);
    assert.equal(P.parseInteger("-1500000"), -1500000);
    assert.equal(P.parseInteger(""), null);
    assert.equal(P.parseInteger("12.5"), null);
    assert.equal(P.parseInteger(null), null);
});

test("reads power_now when the driver has it", () => {
    const r = P.readBattery("BAT0", files({ powerNow: "8400000\n", currentNow: "1000000", voltageNow: "12000000", status: "Discharging\n" }), false);
    assert.equal(r.method, "power");
    close(r.watts, 8.4);
    close(r.volts, 12);
    close(r.amps, 1);
    assert.equal(r.direction, "discharging");
});

test("multiplies current by the live voltage otherwise", () => {
    // The values of a Framework Laptop 13 on battery; UPower would use the 15.64 V design voltage.
    const r = P.readBattery("BAT1", files({ currentNow: "306000\n", voltageNow: "15859000\n", status: "Discharging\n" }), false);
    assert.equal(r.method, "current");
    close(r.watts, 0.306 * 15.859);
});

test("ignores the sign drivers give the current", () => {
    const r = P.readBattery("BAT0", files({ currentNow: "-2000000", voltageNow: "11000000", status: "Discharging" }), false);
    close(r.watts, 22);
});

test("reads the temperature and cycle count when present", () => {
    const d = P.readDetails({ temp: "312\n", cycleCount: "87\n" });
    close(d.celsius, 31.2);
    assert.equal(d.cycles, 87);
    const none = { celsius: null, cycles: null, volts: null, amps: null };
    assert.deepEqual(P.readDetails({ temp: "0", cycleCount: "0" }), none);
    assert.deepEqual(P.readDetails({ temp: null, cycleCount: null }), none);
    const electrical = P.readDetails({ temp: null, cycleCount: null, voltageNow: "12500000", currentNow: "-700000" });
    close(electrical.volts, 12.5);
    close(electrical.amps, 0.7);
});

test("marks a battery without readings unreadable", () => {
    const r = P.readBattery("BAT0", files({ status: "Discharging" }), false);
    assert.equal(r.watts, null);
    assert.equal(r.method, "none");
    assert.equal(P.readBattery("BAT0", files({ powerNow: "5000000000", status: "Charging" }), true).watts, null);
});

test("derives the direction from the status file", () => {
    assert.equal(P.directionOf("Charging", 30, true), "charging");
    assert.equal(P.directionOf("Charging", 0.01, true), "idle");
    assert.equal(P.directionOf("Discharging", 0, true), "discharging");
    assert.equal(P.directionOf("Not charging", 0.4, true), "idle");
    assert.equal(P.directionOf("Full", 0, true), "idle");
    assert.equal(P.directionOf("Unknown", 7, false), "discharging");
    assert.equal(P.directionOf("Unknown", 7, true), "charging");
    assert.equal(P.directionOf(null, 0, true), "idle");
    assert.equal(P.directionOf("Unknown", null, true), "unknown");
});

test("combines batteries into a signed total", () => {
    const a = P.readBattery("BAT0", files({ powerNow: "6000000", status: "Discharging" }), false);
    const b = P.readBattery("BAT1", files({ powerNow: "2000000", status: "Discharging" }), false);
    const s = P.combine([a, b]);
    assert.equal(s.available, true);
    assert.equal(s.direction, "discharging");
    close(s.watts, 8);
    close(s.signedWatts, -8);
    assert.equal(s.volts, null);

    const charging = P.combine([P.readBattery("BAT0", files({ powerNow: "45000000", status: "Charging" }), true)]);
    assert.equal(charging.direction, "charging");
    close(charging.signedWatts, 45);

    const idle = P.combine([P.readBattery("BAT0", files({ currentNow: "0", voltageNow: "17000000", status: "Not charging" }), true)]);
    assert.equal(idle.direction, "idle");
    assert.equal(idle.watts, 0);
    close(idle.volts, 17);
});

test("one unreadable battery makes the sample unavailable", () => {
    const a = P.readBattery("BAT0", files({ powerNow: "6000000", status: "Discharging" }), false);
    const b = P.readBattery("BAT1", files({ status: "Discharging" }), false);
    assert.deepEqual(P.combine([a, b]), P.unavailableSample());
    assert.equal(P.combine([]).available, false);
});

test("falls back to UPower's rate", () => {
    assert.equal(P.sampleFromRate(-8.4, true, false).direction, "discharging");
    close(P.sampleFromRate(-8.4, true, false).watts, 8.4);
    assert.equal(P.sampleFromRate(30, true, true).direction, "charging");
    assert.equal(P.sampleFromRate(0, true, true).direction, "idle");
    assert.equal(P.sampleFromRate(0, true, false).direction, "discharging");
    assert.equal(P.sampleFromRate(0, false, false).available, false);
});

// ---- History ----------------------------------------------------------------------

const sample = (direction, watts) => ({ available: true, direction, watts, signedWatts: 0, volts: null, amps: null });

test("keeps ten minutes of history", () => {
    let h = [];
    h = P.appendHistory(h, sample("discharging", 5), 0);
    h = P.appendHistory(h, P.unavailableSample(), 1000);
    h = P.appendHistory(h, sample("discharging", 7), 2000);
    assert.equal(h.length, 2);
    h = P.appendHistory(h, sample("discharging", 9), P.HISTORY_WINDOW_MS + 1500);
    assert.deepEqual(h.map(p => p.watts), [7, 9]);
});

test("summarizes the latest run in one direction", () => {
    let h = [];
    h = P.appendHistory(h, sample("charging", 40), 0);
    h = P.appendHistory(h, sample("discharging", 6), 5000);
    h = P.appendHistory(h, sample("discharging", 10), 10000);
    h = P.appendHistory(h, sample("discharging", 8), 15000);
    const s = P.recentStats(h, 15000);
    assert.equal(s.direction, "discharging");
    assert.equal(s.count, 3);
    close(s.average, 8);
    assert.equal(s.peak, 10);
    assert.equal(s.lowest, 6);
    assert.equal(s.since, 5000);
    assert.equal(s.switched, true);
    assert.equal(P.recentStats(h.slice(1), 15000).switched, false);
    assert.deepEqual(s.values, [6, 10, 8]);
    assert.equal(P.recentStats(P.appendHistory(h, sample("idle", 0), 20000), 20000), null);
    assert.equal(P.recentStats([], 0), null);
});

test("averages the last readings in the current direction", () => {
    let h = [];
    for (const [t, d, w] of [[0, "charging", 40], [1, "discharging", 6], [2, "discharging", 9], [3, "discharging", 12]])
        h = P.appendHistory(h, sample(d, w), t);
    close(P.averageOfLast(h, 1), 12);
    close(P.averageOfLast(h, 2), 10.5);
    close(P.averageOfLast(h, 6), 9);
    assert.equal(P.averageOfLast([], 3), null);
});

// ---- Display ----------------------------------------------------------------------

test("decides what the power part of the pill shows", () => {
    assert.equal(P.powerSegment(sample("discharging", 8), true, false), "value");
    assert.equal(P.powerSegment(sample("charging", 30), false, false), "value");
    assert.equal(P.powerSegment(sample("charging", 30), true, false), "plug");
    assert.equal(P.powerSegment(sample("charging", 30), true, true), "none");
    assert.equal(P.powerSegment(sample("idle", 0), false, false), "plug");
    assert.equal(P.powerSegment(sample("idle", 0), false, true), "plug");
    assert.equal(P.powerSegment(P.unavailableSample(), false, true), "unavailable");
});

test("shows a plug while plugged in", () => {
    assert.equal(P.usesPlugIcon("idle", true), true);
    assert.equal(P.usesPlugIcon("discharging", true), true);
    assert.equal(P.usesPlugIcon("discharging", false), false);
    assert.equal(P.usesPlugIcon("charging", true), false);
});

test("shows DMS's time only when it fits the reading", () => {
    assert.equal(P.showsTime("charging", true), true);
    assert.equal(P.showsTime("discharging", false), true);
    // Stopped at a charge limit: DMS still has its charging rate.
    assert.equal(P.showsTime("idle", false), false);
    assert.equal(P.showsTime("idle", true), false);
    assert.equal(P.showsTime("unknown", false), false);
});

test("formats watts", () => {
    const f = (w, decimals, extra = {}) => P.formatWatts(w, { decimals, ...extra });
    assert.equal(f(8.43, "auto"), "8.4W");
    assert.equal(f(9.96, "auto"), "10W");
    assert.equal(f(45.2, "auto"), "45W");
    assert.equal(f(8.437, "2"), "8.44W");
    assert.equal(f(8.437, "0"), "8W");
    assert.equal(f(8.43, "1", { sign: "+", decimalPoint: ",", space: true }), "+8,4 W");
    assert.equal(P.signFor("charging", "charging"), "+");
    assert.equal(P.signFor("discharging", "charging"), "");
    assert.equal(P.signFor("discharging", "both"), "−");
    assert.equal(P.signFor("charging", "none"), "");
});

test("rounds the chart's scale above the peak", () => {
    assert.equal(P.chartScale(6.5), 8);
    assert.equal(P.chartScale(4.8), 6);
    assert.equal(P.chartScale(9.6), 15);
    assert.equal(P.chartScale(71), 80);
    assert.equal(P.chartScale(0.4), 0.5);
    assert.equal(P.chartScale(0), 0.2);
});

test("splits the chart into lines", () => {
    const p = (t, watts, direction) => ({ t, watts, direction });
    const segments = P.chartSegments([p(0, 5, "discharging"), p(5, 6, "discharging"), p(10, 40, "charging"), p(15, 41, "charging"), p(100, 42, "charging")], 20);
    assert.equal(segments.length, 3);
    assert.deepEqual(segments[0], { kind: "discharging", times: [0, 5], values: [5, 6] });
    // Joined to the last discharging point, so the line has no hole.
    assert.deepEqual(segments[1], { kind: "charging", times: [5, 10, 15], values: [6, 40, 41] });
    // After missing readings: a hole.
    assert.deepEqual(segments[2], { kind: "charging", times: [100], values: [42] });
    assert.equal(P.chartPeak([p(0, 5, "idle"), p(1, 9, "charging")]), 9);
    assert.equal(P.chartPeak([]), 0);
});

test("draws charging and plugged-in stretches as bands", () => {
    const p = (t, watts, direction) => ({ t, watts, direction });
    const points = [p(0, 5, "discharging"), p(10, 40, "charging"), p(20, 42, "charging"), p(30, 0, "idle"), p(40, 0, "idle"), p(50, 6, "discharging"), p(200, 30, "charging")];
    assert.deepEqual(P.chartBands(points, 20), [
        { kind: "charging", start: 10, end: 30 },
        { kind: "idle", start: 30, end: 50 },
        { kind: "charging", start: 200, end: 200 }
    ]);
    // UPower records "pending charge" once: the band runs to the next point.
    assert.deepEqual(P.chartBands([p(0, 5, "discharging"), p(30, 0, "idle"), p(1300, 3, "discharging")], 900, 43200), [{ kind: "idle", start: 30, end: 1300 }]);
    assert.deepEqual(P.chartBands([p(0, 5, "discharging"), p(30, 0, "idle"), p(1300, 3, "discharging")], 900), [{ kind: "idle", start: 30, end: 30 }]);
    // Without joining, the discharge after the charge does not start from the charge's value.
    const lines = P.chartSegments(points, 20, false).filter(s => s.kind === "discharging");
    assert.deepEqual(lines.map(s => s.values), [[5], [6]]);
});

test("clips the points to a window, reaching its edges", () => {
    const p = (t, watts, direction) => ({ t, watts, direction });
    const points = [p(0, 4, "discharging"), p(10, 8, "discharging"), p(20, 6, "discharging"), p(30, 40, "charging")];
    const clipped = P.clipToRange(points, 5, 25, 15);
    assert.deepEqual(clipped.map(q => q.t), [5, 10, 20, 25]);
    close(clipped[0].watts, 6);
    // Across a change of direction, the edge keeps the inside value.
    assert.equal(clipped[3].watts, 6);
    assert.equal(clipped[3].direction, "discharging");
    assert.deepEqual(clipped.map(q => q.edge === true), [true, false, false, true]);
    // A window between two readings.
    assert.deepEqual(P.clipToRange(points, 12, 18, 15).map(q => q.t), [12, 18]);
    // Windows before and after all the points.
    assert.deepEqual(P.clipToRange(points, -20, -10, 15), []);
    assert.deepEqual(P.clipToRange(points, 40, 50, 15), []);
    // Readings too far apart: nothing to join.
    assert.deepEqual(P.clipToRange(points, 12, 18, 5), []);
    // Unless the earlier one is plugged in, which UPower records once.
    const idle = [p(0, 0, "idle"), p(100, 4, "discharging")];
    assert.deepEqual(P.clipToRange(idle, 40, 60, 15, 1000).map(q => [q.t, q.watts, q.direction]), [[40, 0, "idle"], [60, 0, "idle"]]);
    // Same direction on both sides: interpolated.
    assert.deepEqual(P.clipToRange([p(0, 4, "discharging"), p(20, 8, "discharging")], 5, 15, 30).map(q => q.watts), [5, 7]);
});

test("merges a recent fetch of UPower's history", () => {
    const p = (t) => ({ t, watts: t, direction: "discharging" });
    assert.deepEqual(P.mergeHistory([p(0), p(10), p(20), p(30)], [p(25), p(35)], 5).map(q => q.t), [10, 20, 25, 35]);
    assert.deepEqual(P.mergeHistory([p(0), p(10)], [], 5).map(q => q.t), [10]);
});

test("places the time axis labels on round local times", () => {
    assert.equal(P.timeTickStep(10 * 60000, 600, 50), 60000);
    assert.equal(P.timeTickStep(10 * 60000, 200, 50), 5 * 60000);
    assert.equal(P.timeTickStep(24 * 3600000, 600, 60), 3 * 3600000);
    // 01:37:30 to 01:44:00 UTC+1, every 2 minutes: 01:38, 01:40, 01:42, 01:44
    const hour = 3600000;
    const start = Date.UTC(2026, 10, 14, 0, 37, 30);
    assert.deepEqual(P.timeTicks(start, start + 6.5 * 60000, 2 * 60000, hour).map(t => new Date(t + hour).toISOString().slice(11, 16)), ["01:38", "01:40", "01:42", "01:44"]);
});

test("reads UPower's rate history", () => {
    assert.equal(P.upowerObjectPath("BAT1"), "/org/freedesktop/UPower/devices/battery_BAT1");
    assert.equal(P.upowerObjectPath("macsmc-battery"), "/org/freedesktop/UPower/devices/battery_macsmc_battery");
    assert.equal(P.upowerObjectPath("/sys/devices/x/power_supply/BAT0/"), "/org/freedesktop/UPower/devices/battery_BAT0");
    assert.equal(P.upowerObjectPath(""), "");
    const points = P.parseUPowerHistory("([(uint32 1794618067, 4.7702, uint32 0), (1794617947, 4.052994285714286, 2), (1794617797, 40.2, 1), (1794617692, 0.0, 4)],)");
    assert.deepEqual(points.map(p => p.t / 1000), [1794617692, 1794617797, 1794617947, 1794618067]);
    assert.deepEqual(points.map(p => p.direction), ["idle", "charging", "discharging", "discharging"]);
    close(points[2].watts, 4.052994285714286);
    assert.deepEqual(P.parseUPowerHistory("Error: GDBus.Error"), []);
});

test("reserves two integer digits", () => {
    assert.equal(P.reserveTwoDigits("8.4W"), "08.4W");
    assert.equal(P.reserveTwoDigits("+8,44 W"), "+08,44 W");
    assert.equal(P.reserveTwoDigits("45W"), "45W");
    assert.equal(P.reserveTwoDigits("120W"), "120W");
});

test("formats durations for vertical bars", () => {
    assert.equal(P.verticalDuration(2 * 3600 + 41 * 60 + 30), "02\n41");
    assert.equal(P.verticalDuration(15 * 3600), "15\n00");
});

if (failed > 0) {
    console.log(`\n${failed} test(s) failed`);
    process.exit(1);
}
console.log("\nall tests passed");
