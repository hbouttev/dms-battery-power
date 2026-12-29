# Changelog

What changed for users in each version, newest first, grouped as Added, Changed, Removed and
Fixed. DMS offers every change on `main` as a plugin update; versions mark the tested states,
and each has a git tag (`v1.0.0`).

## 1.1.0 (2026-12-28)

### Added

- *Battery direction*: horizontal or vertical, as in DMS's battery widget.
- *Power profile*: circle or segments, as in DMS's battery popout.

### Changed

- The popout has the look of DMS 2.2's battery popout: one card with the power as a large
  number, the battery's level as a bar that waves while charging, round power profile buttons,
  and smaller tiles. The capacity moved to *Details*, and other devices' batteries are bars.
- With the chart on, the popout says when there is no power to chart, such as at the charge
  limit, instead of only hiding the chart.
- The buttons at the top of the popout open the plugin's settings and DMS's battery settings.
- The Icon style is horizontal by default, and shows an alert when the battery is low.

### Removed

- The Outline battery style, which DMS 2.2's battery widget no longer has.

## 1.0.1 (2026-12-28)

### Changed

- Needs DMS 2.2.0 or later.
- The battery indicator follows DMS 2.2's battery widget: its four colors (Primary, Theme, Low
  and charging, Level), a single color for the percentage in the meter, red text when the
  battery is low, and an open arc with the percentage beside it for the Circle style.

### Fixed

- The plugin did not load on DMS 2.2: `Cannot assign to non-existent property "levelColors"`.
- The critical battery animation also stops when DMS's motion is turned off.

## 1.0.0 (2026-11-14)

First version.

- The battery's live power in a bar pill: drawn from the battery, or going into it while
  charging. Read from sysfs every few seconds (5 by default) with the live voltage, falling
  back to UPower's rate when sysfs cannot be read.
- A plug while plugged in, also when the laptop runs on its battery above a charge limit.
- An optional battery indicator drawn like DMS's battery widget, with the same styles, colors
  and options.
- A popout with the recent power (average, peak, and an optional chart), the battery's health
  and capacity, other devices' batteries, each battery when there are several, and the power
  profile. The voltage, current, temperature and charge cycles are under *Details*.
- A history chart in the settings, with times and the value under the pointer: the last 10
  minutes from the plugin's readings, or the past week from UPower's history, 2 hours at a
  time. Charging and plugged-in stretches are shaded behind the power drawn.
- Click actions for this popout, DMS's battery popout, the power profile and the process list.
  With the bar's hover popouts, hovering opens the popout a click opens, or this one.
- The remaining time is hidden when it does not match the reading, such as DMS's stale
  estimate when the charge stops at a limit.
- The plug shows only when a charger is online: UPower can miss an unplug and keep saying
  plugged in.
