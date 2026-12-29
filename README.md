# Battery Power for DMS

A [Dux Shell (DMS)](https://duxlabs.dev/docs/dms/) plugin that shows the laptop battery's live
power in the bar: what the laptop draws from the battery, or what the charger puts into it.

- Read from the kernel every few seconds (5 by default, 1 to 30), with the battery's live
  voltage.
- Optionally shows the battery like DMS's battery widget (same styles, colors and options),
  opens DMS's battery popout and switches the power profile, so one pill can replace both.
- A popout with the recent power's average and peak, an optional chart, and the power
  profile, laid out like DMS's battery popout. By default it also shows what that one does
  (health, other devices' batteries, each battery), so one popout is enough. The voltage,
  current, capacity, temperature and charge cycles are one click away, under *Details*.

<img src="assets/bar.png" width="250" alt="Two bar pills: a bolt and 4,9W, then a battery icon, 58%, a bolt and 5,4W">

<img src="assets/popout.png" width="440" alt="The popout: 7,0 W drawn from the battery in large type; 68%, discharging, 7h 41m left; a bar of the battery's level; three round power profile buttons; tiles with the average, peak and health; Processes and Details buttons">

## Why not DMS's own battery widget?

DMS's battery widget can show the charge or discharge rate, from UPower. UPower refreshes that
rate only about every 30 seconds, and for batteries that report a current but no power (many
laptops, Framework ones among them), it multiplies the current by the battery's design voltage
rather than the live one. The live voltage follows the charge, so the rate is too low on a
well-charged battery and too high on a low one. On a Framework Laptop 13 (15.64 V design),
the voltage was 15.9 V at 58% and 16.9 V at 85%: UPower's rate read 1.5% and 8% low.
Batteries that report their power (`power_now`) give UPower the right value: for them, the
difference is only how often it is read.

UPower can also miss the charger being unplugged, when the kernel sends no event for it: it
then says plugged in until the next plug, and DMS's battery widget with it. When UPower says
plugged in while the battery discharges, this plugin checks the chargers' `online` files.

This plugin reads `power_now`, or `current_now` × `voltage_now`, and `status` from
`/sys/class/power_supply/<battery>` itself, at the interval you choose. It finds the batteries
through UPower, as DMS does, and falls back to UPower's rate when the sysfs files cannot be
read.

## Requirements

- DMS 2.2.0 or later.
- Linux, on a laptop with a battery.
- `gdbus`, which comes with GLib, for the settings page's week of history. Without it, the rest
  works and that chart says what is missing.

Tested on a Framework Laptop 13 with CachyOS and DMS 2.2.1.

## Installation

From DMS: Settings → Plugins → browse → *Battery Power*. Or by hand:

```sh
git clone https://github.com/hbouttev/dms-battery-power \
    ~/.config/dms/plugins/batteryPower
```

then enable it in Settings → Plugins, and add the *Battery Power* widget to a bar
(Settings → Bar widgets).

## The bar pill

| State | Shows |
| --- | --- |
| On battery | A bolt and the power drawn, e.g. `5.2W` |
| Plugged in, on the battery | A plug and the power drawn: above a charge limit, the laptop runs on its battery until it gets back to the limit |
| Charging | A filled bolt in the accent color and the charge rate, e.g. `+45W` (or nothing, see *While charging*) |
| Plugged in, not charging | A plug |
| No reading | A dimmed bolt and a dash |

While charging, the number is the power going into the battery, not what the laptop uses: the
charger powers the laptop directly. When the battery is full or held at a charge limit, nothing
flows through it, so there is nothing to show.

### Settings

| Setting | Default | |
| --- | --- | --- |
| Read every | 5 s | From 1 to 30 seconds. |
| Smoothing | Off | Show the average of the last 3, 6 or 12 readings. Plugging in or unplugging starts a new average. |
| Battery | Automatic | Shown with several batteries. Automatic uses `DMS_PREFERRED_BATTERY` when it is set, as DMS does, otherwise adds them up. |
| Show the bolt icon | On | |
| Decimals | Automatic | One under 10 W and none above, like DMS's widget; or always 0, 1 or 2. |
| Sign | + while charging | Or + charging and − discharging, like DMS's widget, or none. |
| While charging | Show the charge rate | Or hide the power while charging. |
| Fixed width | On | Keeps the room of two digits, so the pill keeps its width between 0 and 99 W. |
| Battery style | Hidden | Icon, Solid, Circle or Duo, as in DMS's battery widget. |
| Battery direction | Horizontal | Or vertical, as in DMS's battery widget. Duo has no direction. |
| Show percentage, Only on battery, Show remaining time, Only on battery | On, off, off, off | As in DMS's battery widget. |
| Panel content | Power and battery | Or power only, which links to DMS's battery popout instead. |
| Power profile | Circle | Or segments, as in DMS's battery popout. |
| Show the chart | Off | The power over the last 10 minutes, with its scale. |
| Click | Open the power panel | Or DMS's battery popout, switch the power profile, the process list, these settings, or nothing. When the bar opens popouts on hover, hovering opens the popout a click opens, or the power panel. |
| Right click | Switch the power profile | Same choices. Switching cycles through the profiles, like a right click on DMS's battery widget. |
| Scroll to change brightness | Off | Like scrolling on DMS's battery widget. |

The battery's colors follow the bar's battery color setting (Primary, Theme, Low and charging
or Level) and DMS's critical battery animation. One difference: on bars that draw a background
behind pills, DMS's battery pill turns its whole background red when critical, while this one
pulses only the battery and its text, since plugins cannot change their pill's background.
Vertical bars show the number on one line, with at most one decimal, and the unit below.

## When it reads

Only while someone looks: a pill on a visible bar (an auto-hidden bar pauses it), its popout,
or the settings page. It starts no process for that: the files are read in the shell, off its UI
thread, with Quickshell's `FileView`. When the charger is plugged in or out, it reads again a moment
later instead of waiting for the next tick.

The popout's chart covers the last 10 minutes, or the time since the last plug or unplug. The
settings page has a larger chart, with times and the value under the pointer: the last 10
minutes from the plugin's readings, or the past week from UPower's history, 2 hours at a time
(move with the arrows, by dragging, or by scrolling sideways). The line is the power drawn from
the battery; charging and plugged-in stretches are shaded behind it, so a charge does not
flatten the scale. UPower records its rate about every 30 seconds, from the design voltage; the
plugin asks for it with `gdbus` (UPower answers without root), only while the settings page is
open: the week a moment after it opens, then the last minutes every minute while that chart
shows it. The readings pause with the pill, so the 10-minute chart can start late or have
holes. The battery's temperature and charge cycles are read only while the popout shows its
details, and only when the driver reports them; so are the voltage and current of batteries
read from `power_now`. *Details* stays open or closed as you leave it.

## IPC

```sh
dms ipc call batteryPower status    # JSON: power, direction, voltage, current, source, per battery
dms ipc call batteryPower watts     # the power shown in the bar, e.g. 5.21
dms ipc call batteryPower refresh   # read now
```

Values are only fresh while the plugin reads (see above); `status` says when it last did.

## Development

```sh
node tests/run.mjs          # logic tests
node tests/typecheck.mjs    # JSDoc types (TypeScript through npx)
dms ipc call plugins reload batteryPower
```

[`logic/Power.js`](logic/Power.js) holds the pure logic (parsing, combining batteries,
history, formatting), typed with JSDoc. `PowerDaemon.qml` owns the readings and their history,
and reads each battery through `BatteryReader.qml`. `PowerWidget.qml` (bar pill),
`PowerPanel.qml` (popout) and `PowerSettings.qml` only render it; `PowerChart.qml` draws both
charts, `UPowerHistory.qml` fetches UPower's history, and `PowerTexts.qml` holds the wording.

The battery part of the pill draws DMS's own `BatteryMeter` with DMS's `BatteryService`, but
the logic around it (which text goes where for each style, the colors, the critical pulse)
follows DMS's `Modules/DBar/Widgets/Battery.qml`. Likewise, the battery parts of the popout
follow `Modules/DBar/Popouts/BatteryPopoutContent.qml` and the files it uses, and the charts
follow `Modules/DBar/Popouts/BatteryHistoryChart.qml`. After a DMS update, compare them with
`PowerWidget.qml`, `PowerPanel.qml` and `PowerChart.qml`.

## License

MIT
