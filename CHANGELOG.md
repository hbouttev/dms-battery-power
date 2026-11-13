# Changelog

What changed for users in each version, newest first, grouped as Added, Changed, Removed and
Fixed. DMS offers every change on `main` as a plugin update; versions mark the tested states,
and each has a git tag (`v1.0.0`).

## Unreleased

### Added

- A setting to hide the power panel's chart (shown by default).
- The power panel shows what DMS's battery popout does: the battery's health and capacity,
  other devices' batteries, each battery when there are several, and power-profile warnings.
  *Panel content* → *Power only* keeps the previous panel.
- A *Details* button in the power panel shows the voltage, current, temperature and charge
  cycles. They are hidden by default, and the panel remembers the choice.

### Changed

- While plugged in, the pill shows a plug instead of a bolt, also when the laptop runs on its
  battery above a charge limit. When nothing flows, the plug now shows beside the Solid,
  Outline, Circle and Duo battery styles too, which only show a bolt while charging.

### Fixed

- No remaining time is shown when the charge stops at a limit: DMS kept its last charging rate
  and showed a time while nothing flowed.

## 1.0.0 (2026-11-13)

First version: the battery's live power in a bar pill, read from sysfs every few seconds with
the live voltage, an optional battery indicator drawn like DMS's battery widget, a popout with
the recent power, its statistics and the power profile, and click actions for DMS's battery
popout, the power profile and the process list.
