# Changelog

All notable changes to LarpScanMax are listed here, newest first.
Versions follow [Semantic Versioning](https://semver.org/) (MAJOR.MINOR.PATCH).
LarpScanMax is pre-1.0: it is still being tested and things may change.

## [Unreleased]

### Added
- `ROADMAP.md` with the plan for upcoming versions (0.2 quality of life, 0.3 visual update,
  0.4 more tools and scans, 0.5 optimization, 0.6 custom requests, 0.7 to 0.9 open slots,
  1.0 official release).

## [0.1.2] - 2026-12-06

### Added
- Device names: devices the router cannot name are now asked directly (Bonjour/mDNS,
  then NetBIOS), so far more devices show a name in the report.
- Maker labels for virtual machines and a few well-known brands, based on the MAC address.
- The Xfinity (Comcast) DNS servers and a few more public DNS services are recognised.

### Changed
- The happy `success.gif` now shows from 95% until the scan finishes, and the random
  scan GIFs stop cycling at that point.
- A DNS server that is not your router and not a well-known public DNS is now only a
  note when the DNS hijack test passes. It stays a warning if the test fails.

## [0.1.1] - 2026-12-06

### Added
- Version number shown in the window title and at the top of every report.
- `icon.png` / `icon.ico` support: the picture shows top left in the window and the
  same icon is used for the exe and the taskbar.

### Fixed
- Mode picker: the three scan choices no longer overlap, so no text is cut off.
- The percent counter is visible again (the elapsed-time label was covering it).
- Duplicate word in the scan description ("About about 20 to 30 minutes").
- Network scan: handles a connection that has more than one IP address or gateway.

## [0.1.0] - 2026-12-06

### Added
- First release: one window with a PC health + malware scan and a home network scan.
- Mode picker: PC health, Home network or Both, plus Quick or Full for the PC scan.
- Home network scan: device discovery, open ports and risky services, Wi-Fi security,
  router checks (admin page, UPnP, DNS, DHCP) and a comparison with the previous scan.
- One combined report saved to the Desktop, with the verdicts at the top.
- White and pink theme, with a wide GIF box: `sleepy.gif` on the picker screen, random
  scan GIFs every 20 seconds during the scan and `success.gif` when it finishes.
- Progress bar, elapsed timer and simulated terminal along the bottom.
- Single-file build with no installs needed (`Build-LarpScanMax.ps1`).
