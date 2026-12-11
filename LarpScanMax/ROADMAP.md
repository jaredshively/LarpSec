# LarpScanMax Roadmap

This is the plan for where LarpScanMax is heading. It is a guide, not a promise: if testing
shows something needs attention sooner, it moves up. Every change that ships is listed in the
[changelog](CHANGELOG.md).

**Current version: 0.2.9.3**

## How versions work

LarpScanMax follows [Semantic Versioning](https://semver.org/) and stays below 1.0 until it is
ready for an official release.

- **Minor version (0.2.0, 0.3.0, ...)** is a planned release with a theme, listed below.
- **Patch version (0.2.1, 0.2.2, ...)** is a bug fix between planned releases.
- **Hotfix (0.2.9.1, ...)** is a small docs, branding or false-warning fix to a patch.
- **1.0.0** is the official release.

## Plan

| Version | Theme | What goes in it |
|---|---|---|
| 0.1.x | First builds | Core app, PC scan, home network scan and early fixes |
| 0.2 | Quality of life | Big usability improvements, quieter and more useful warnings, small fixes (current) |
| 0.3 | Major visual update | A redesigned look, layout and animations |
| 0.4 | More tools and scans | New checks and new scan types |
| 0.5 | Optimization | Faster scans and lower resource use |
| 0.6 | Custom requests | Features requested by users and friends |
| 0.7 to 0.9 | Open slots | Changes that testing shows are needed |
| 1.0 | Official release | Tested on several real PCs and networks, polished, and tagged as the first stable version |

## 0.2 (quality of life)

Shipped in 0.2.0:

- Detections inside archives and disk images (such as a Kali ISO) are judged separately from
  live threats instead of showing "NOT CLEAN".
- New devices with randomized addresses, and the router's HTTP admin page and MQTT port when
  HTTPS is offered, are shown as notes with an explanation instead of warnings.
- Quieter reports: LarpScanMax no longer flags itself, and Tailscale hosts entries, random
  listening ports, aim trainers and the Maps service no longer raise warnings.
- A few more maker labels.

Shipped in 0.2.1 (fixes from the first end-to-end test of PC, Network and Both modes):

- The Downloads review works again (it always found 0 files), and a new warning lists ISO and
  other disk-image files in Downloads, Desktop and Documents.
- Store apps no longer show as unsigned, app updates (such as OneDrive) no longer look like new
  scheduled tasks, and self-built PCs show "not set by the maker" instead of placeholder text.

Shipped in 0.2.2:

- The start screen asks for the person's name, and the report is saved as
  `<name> - <scan type>.txt` (for example `Sam - Quick.txt` or `Sam - Net + Full.txt`).

Shipped in 0.2.3:

- A clear warning when a scan is not run as administrator, and fixes for the Defender
  exclusions count and the router label.

Shipped in 0.2.4:

- The system info panel lists every storage drive (internal, USB, memory cards, discs)
  instead of only C:.

Shipped in 0.2.5:

- The system info panel shows each monitor's real resolution (not the scaled one), its
  refresh rate and its name.

Shipped in 0.2.6 (from tester reports):

- Fixes for false "new since last check" warnings after an update, garbled extension
  names, duplicate/ISP DNS warnings, update age, "never" full scans and a squashed table.

Shipped in 0.2.7:

- The health check no longer flags LarpScanMax.exe itself when it runs from Downloads.
- New check: anything named LarpScanMax must have the same SHA256 as the running app, or it is a WARN.

Shipped in 0.2.8:

- New flame mascot artwork as the app's icon, window picture and admin popup art (brand base for 0.3).

Shipped in 0.2.9:

- The logo gets a thin outline in the flame's own pink so it reads on light, dark and colored themes.

Shipped in 0.2.9.1:

- Branding audit: the flame mascot is now the logo on both READMEs, and every version label matches.
- No more false "new since last check" when a Microsoft Store app updates.

Shipped in 0.2.9.2:

- Firefox's built-in add-ons (such as New Tab) are no longer listed or flagged as extensions.

Shipped in 0.2.9.3:

- The exe shows its real version (not 0.0.0.0) on hover and in Properties > Details.

Still open for 0.2.x:

- More maker labels for devices (send in the brands you see in your reports).
- Other small usability fixes found while testing.

## Ideas for later

These are not scheduled yet. They are here so they are not forgotten.

- Extra scan types and checks (0.4).
- Speed and resource tuning for long scans (0.5).

## Suggest something

Found a problem or have an idea? Open an issue in this repository.
