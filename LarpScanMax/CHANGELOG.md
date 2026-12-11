# Changelog

All notable changes to LarpScanMax are listed here, newest first.
Versions follow [Semantic Versioning](https://semver.org/) (MAJOR.MINOR.PATCH).
LarpScanMax is pre-1.0: it is still being tested and things may change.

## [0.2.9.3] - 2026-12-11

### Fixed
- **The exe showed version 0.0.0.0** when you hovered over it or opened Properties > Details.
  It now shows the real version, product name, description, company and copyright. All the
  version numbers come from the one `Version` line in LarpScanMax.cs, so they can't drift, and
  CI fails if the built exe's file version doesn't match it.

## [0.2.9.2] - 2026-12-11

False-warning hotfix from a 0.2.9 test report.

### Fixed
- **Firefox's own New Tab page was listed as a browser extension**, and showed as "new since last
  check" the first time Firefox was installed. Firefox's built-in and Mozilla system add-ons
  (`isBuiltin`, `isSystem`, or an `@mozilla.org`/`@mozilla.com` id) are now skipped.

## [0.2.9.1] - 2026-12-11

Branding and docs hotfix, plus one false-warning fix found in a test report.

### Fixed
- **The repo README now shows the flame mascot.** Before, the only logo there was a small face
  in the projects table. The outlined mascot is now at the top of the page.
- **LarpScanMax README** shows the outlined mascot in full resolution at the top, and its
  version label said 0.2.3 (roadmap table: 0.2.7). Both now say 0.2.9.1.
- **Version labels in reports.** `PcScan.ps1` and `NetScan.ps1` still printed 0.2.7 at the top
  of each report, and the PC report's header still said "LarpScan". They now say LarpScanMax and
  match the app's version. The PC report's title line now says "LARPSCANMAX - PC HEALTH REPORT".
- **False "New since last check" after a Microsoft Store app updates.** Store apps keep their
  version in the package folder name (`WindowsApps\Claude_19.9903.0.0_x64__...`), so an update
  showed the same service as both new and removed. That version number is now ignored when
  comparing, like version folders already were.

## [0.2.9] - 2026-12-11

### Changed
- **The logo works on any background.** The mascot art now has a thin sticker-style outline
  in the flame's own pink, so its dark linework no longer disappears on dark or mid-tone themes. It still has
  a fully transparent background (no box behind it). The small icon sizes get a rim in the same pink
  so the dark face tile stays visible on a dark taskbar. Ready for whatever theme 0.3 brings.

### Added
- `brand/larpscanmax-sticker.png`: the outlined master. `brand/larpscanmax-master.png` (no
  outline) is still there for light-only uses.

## [0.2.8] - 2026-12-11

### Changed
- **New look: the flame mascot.** LarpScanMax has new artwork (a pink and black flame mascot
  with terminal windows). It is the exe's file icon, the window and taskbar icon, the picture
  at the top left of the window, and it sits next to the title on the "admin access required"
  popup. This is the brand base for the 0.3 redesign.
- **The icon is sharp at every size.** `icon.ico` holds 16 to 256 px. Up to 64 px it shows a
  close-up of the mascot's face, because the full scene turns to noise that small; 128 and 256 px
  show the full scene. The window and taskbar now use the icon file itself instead of the
  blurry 32 px copy Windows pulled out of the exe.

### Added
- `brand/` folder: the original art (`source-art.png`), a clean transparent master
  (`larpscanmax-master.png`), the face tile (`larpscanmax-face.png`) and `make_icons.py`,
  which rebuilds `icon.png` and `icon.ico` from the art (needs Python and Pillow).

## [0.2.7] - 2026-12-11

### Fixed
- **LarpScanMax flagged itself as a suspicious indicator** when it was run straight from the
  Downloads folder (a tester's PC got a WARN for `LarpScanMax.exe`). The health check now
  skips only the running process that started the scan (matched by its process ID, never by
  name), and the report shows that process's path and SHA256 hash so it can be checked against
  the published hash. Any other process or file called `LarpScanMax.exe` is still flagged.

### Added
- **LarpScanMax copies check (every health check).** Every running program and every file named
  `LarpScanMax*.exe` in each user's Downloads, Desktop, Documents, OneDrive and Temp folders is
  compared by SHA256 with the app that is running. Same hash = a copy of this app. A different
  hash is a WARN: an old version, or something using the name to hide. A name alone is never trusted.

## [0.2.6] - 2026-12-11

From the first tester reports (two PCs running 0.2.3).

### Fixed
- **False "New since last check" warnings after updating LarpScanMax.** Baselines saved by
  older versions kept version-number folders and random high ports, so the same scheduled
  task, startup entry or Windows listener looked both new and removed. Old baselines are now
  converted to the current format before comparing. Services now ignore version folders too,
  so a Chrome or Edge update no longer makes its service look new.
- **Garbled browser extension names** such as `AdBlock â€” block ads` or `McAfeeÂ®`.
  Extension files are now read as UTF-8.
- **DNS servers listed twice and flagged as a warning.** A disconnected Wi-Fi adapter's old
  DNS servers were counted, and any ISP DNS that is not on the known list was a WARN. Only
  connected adapters are checked now, each server is listed once, and an unfamiliar DNS server
  is only a WARN if made-up website names resolve (the same hijack test the network scan uses).
- **"Last update 1 days ago" for an update installed the same day.** The age is now counted in
  whole calendar days, and an update Windows dates as tomorrow counts as today.
- **"Last full scan: (age 4294967295 days)"** when Defender has never run a full scan. It now
  says `never`.
- **Scheduled tasks table squashed** so its last column printed one letter per line when task
  names were long.

## [0.2.5] - 2026-12-11

### Fixed
- **The system info panel showed the wrong screen size with display scaling on.** A
  2560x1440 monitor at 125% scaling showed as `2048x1152`. The panel now reads each
  monitor's real resolution from Windows, whatever the scaling.

### Changed
- **Each monitor gets its own line with its name and refresh rate**, for example
  `Display  DELL S2721DGF  2560x1440 @ 165 Hz`. With more than one monitor they are
  numbered, the main monitor comes first and is marked `(main)`.

## [0.2.4] - 2026-12-11

Requested by a tester.

### Changed
- **The system info panel shows every storage drive, not just C:.** Each internal drive,
  USB drive or memory card, and disc gets its own `Disk (X:)` line with used and total
  space; removable drives and discs are marked. Empty card readers and empty disc drives
  are skipped, and so are network drives. When there are many drives the panel text gets a
  little smaller so everything still fits.

## [0.2.3] - 2026-12-09

Fixes from testing 0.2.2.

### Fixed
- **A scan without administrator rights looked like a PC full of problems.** Without admin
  rights Windows blocks many checks, so every program showed a signature "Error", restore
  points and Defender exclusions could not be read, and saved comparisons failed with
  "access denied". Now, if the app opens without admin rights (for example started from a
  plain PowerShell window), a small window appears in front of it right away: pink digital
  rain behind a message board that says admin access is required, with **Restart as admin**
  (shows the Windows prompt) and **Close**. The scan cannot be started from there. As a
  backup, a PC report made without admin rights also gets a banner at the top and a
  `FAIL Run as administrator` result.
- **"Defender exclusions: 3" when there were none.** Without admin rights Windows returns the
  text "N/A: Must be an administrator to view exclusions", which was counted as exclusions.
  That text is no longer counted; the check now says it could not be read.
- **The router label was still cut off.** `[router]` now comes first in the Name column.
- The signature check now writes the first error it hits into the report, to make problems
  easier to diagnose.

## [0.2.2] - 2026-12-09

### Changed
- **Shorter report names with the person's name.** The start screen has a "Your name" box
  (required, Enter starts the scan). The report is saved as `<name> - <scan type>.txt`, for
  example `Sam - Quick.txt`, `Sam - Full.txt`, `Sam - Net.txt` or `Sam - Net + Quick.txt`,
  instead of `LarpScanMax_<PC>_<date>_<time>.txt`. A second report with the same name gets
  ` (2)` added. The name is also shown at the top of the report.

## [0.2.1] - 2026-12-09

Fixes found in the first real end-to-end test (v0.1.2 full scan and v0.2.0 Both + Quick).

### Fixed
- **Downloads review always found 0 files.** The folder search used a wildcard path
  (`C:\Users\*\Downloads`) together with a recursive search, which makes Windows PowerShell
  treat `Downloads` as a file-name filter. Each user's Downloads folder is now listed by name,
  plus the current user's real Downloads location if it was moved to another drive.
- **Microsoft Store apps showed as "NotSigned"** (for example Widgets and the Start feed).
  Store apps are signed as a whole package, not file by file. Files in a Store or system
  package are now treated as signed.
- **App updates looked like new scheduled tasks or startup entries.** Apps such as OneDrive
  keep each version in its own folder, so every update looked new. Version-number folders are
  ignored when comparing with the last check. The first check after updating may list these
  once while the saved baseline catches up.
- **Placeholder PC model and serial.** Self-built PCs often report "To Be Filled By O.E.M.".
  The report and the window now say the maker did not set it.
- **Network device names were cut off** (for example the router's maker label). The Name
  column is wider.
- **Quick scan time estimate.** Quick scans finished in 3 to 4 minutes in testing, so the
  estimate now says about 5 to 30 minutes instead of 20 to 30.

### Added
- **Disk image files warning.** ISO, IMG, VHD, VHDX, VMDK and OVA files in each user's
  Downloads, Desktop and Documents are listed with size and date and raised as a warning.
  Most people never have one, so one you do not remember is worth a look. Security and
  pen-testing images (Kali, Parrot and similar) are labelled, with a note that Defender
  flagging tools inside them is expected. Skipped with `-SkipDownloads`.

## [0.2.0] - 2026-12-06

Quality-of-life release: fewer false alarms, clearer explanations, and a fix for a report that
wrongly said "NOT CLEAN". Nothing was removed; checks that found real problems still do.

### Fixed
- **Malware scan wrongly said "NOT CLEAN - cleanup failed" for files inside archives.**
  Defender looks inside ISO, ZIP, VHDX and similar files. When it flags something in there
  (for example the hacking tools bundled in a Kali Linux ISO), it cannot remove one file from
  the middle of an archive, so the scan used to report "active threats remaining" even though
  nothing was running or installed. Now:
  - Detections inside an archive or disk image get their own verdict, `ARCHIVE REVIEW`, shown
    as a warning (not a failure). It names the file and the number of items.
  - For files that look like a security/pen-testing image (Kali, Parrot and similar) the
    report says this is expected and to check the SHA256 against the official download
    page, or delete the file. For any other archive it says not to open it and to delete it
    if you do not recognize it.
  - Anything Defender finds outside an archive is judged exactly as before (`NOT CLEAN`,
    `THREATS FOUND AND REMOVED`).
  - The "Defender threats" history check follows the same rule.
  - The detection list has a new `Where` column: `ON SYSTEM` or `in archive`.
- **LarpScanMax listed itself as an unsigned program.** The program that started the scan is
  now skipped in the signature check (it is noted in the report). Other unsigned programs
  are still reported.
- **Tailscale made the hosts file look suspicious.** Tailscale adds the names of your own
  devices to the hosts file. Those lines (100.x.x.x ... .ts.net) are now listed separately
  and not counted. Any other hosts-file entry still counts.
- **"Defender last scan" ignored full scans.** It now uses whichever scan is newer, quick or
  full, and says which one.
- **Aim trainers were flagged as crack tools.** In "Suspicious folder names", `trainer` now
  only matches as a whole word, so a folder like `FPSAimTrainer` is no longer flagged.
- **"Failed services" warned about Downloaded Maps Manager (MapsBroker).** That service often
  stops with an error and is harmless. It is still listed in the report but not counted.
- **"Firewall allow-rules" was noisy.** The same program usually has a TCP and a UDP rule, so
  the report now shows one line per program. Programs in a Temp folder are called out
  (often leftovers from an installer or exam software; the rule is safe to delete).
- **"New since last check: Listening programs" fired on every run.** Windows and signed apps
  pick a new random high port each time they start, so these looked new every time. Those
  ports are now treated as one "dynamic" entry. The first check after updating may still list
  some listeners as new, one time only, while the saved baseline catches up.

### Changed
- **Network scan: new devices with a private (randomized) MAC address are now a note.**
  Phones, tablets and laptops use a private address that can change, so a device you know
  can look new. These show as `[INFO] New device (private MAC)`. New devices with a normal
  MAC address stay a warning.
- **Network scan: the router's plain-HTTP admin page is a note when the router also offers
  HTTPS.** This is common on home routers. The note explains the real risk (someone already on
  your network could watch a login typed over http) and says to log in with https://. It stays
  a warning when HTTPS is not offered at all.
- **Network scan: MQTT (port 1883) on the router is a note when the router also offers
  HTTPS.** ISP-supplied routers often run it for their own app or smart-home features. The
  note says the scan only looks from inside your network, so it cannot tell whether the port is
  reachable from the internet. MQTT on any other device stays a warning.
- **Notes are no longer lost.** `[INFO]` items are listed at the end of the network summary
  under "Notes (not problems)".
- **More maker labels:** Apple (28:FF:3C), Samsung (A0:D0:5B) and CommScope, the maker of many
  ISP routers (D4:6C:6D), checked against the IEEE registry.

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
