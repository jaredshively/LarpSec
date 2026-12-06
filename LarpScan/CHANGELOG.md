# Changelog

All notable changes to LarpScan are listed here, newest first.
Versions follow [Semantic Versioning](https://semver.org/) (MAJOR.MINOR.PATCH).
LarpScan is in **beta**: it works, but it has only been tested on the author's own PC.
Its successor with a home network scan is [LarpScanMax](../LarpScanMax/).

## [0.1.0-beta] - 2026-12-06

### Added
- Single-file Windows program (`LarpScan.exe`) that runs a PC health check and a full
  Microsoft Defender malware scan, then saves a report to the Desktop.
- Full scan by default, with a quick scan option (`-QuickScan`) for about 20 to 30 minutes.
- A large set of checks: system and hardware, disks, Windows Update, security settings,
  accounts and remote access, persistence, running program signatures, installed software,
  browser extensions, network red flags, cryptominer indicators, recent downloads, backups
  and a comparison with the previous run.
- Window with a fastfetch-style system panel, picture and GIF slots, progress bar,
  elapsed timer and a simulated terminal.
- 18+ confirmation at start.
- Version number shown in the window title and in the report header.

### Fixed
- The simulated terminal no longer shows the real username or PC name.
- The terminal is drawn by the program itself so it cannot trigger Windows alert sounds.
- Raw non-ASCII characters removed from the source so it builds reliably.

### Known issues
- The progress bar is an estimate. Defender does not report real scan progress.
- The exe is not code-signed, so Windows SmartScreen shows a warning.
