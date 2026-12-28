# Changelog

What changed for users in each version, newest first, grouped as Added, Changed, Removed and
Fixed. DMS offers every change on `main` as a plugin update; versions mark the tested states,
and each has a git tag (`v1.0.0`).

## 1.0.1 (2026-12-28)

### Changed

- Needs DMS 2.2.0 or later.
- The battery indicator follows the four battery colors of DMS 2.2 (Primary, Theme, Low and
  charging, Level), and its percentage is in a single color, as in DMS's battery widget.

### Fixed

- The plugin did not load on DMS 2.2: `Cannot assign to non-existent property "levelColors"`.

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
