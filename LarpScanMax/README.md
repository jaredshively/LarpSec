<p align="center">
  <img src="brand/larpscanmax-sticker.png" alt="LarpScanMax flame mascot" width="220">
</p>

<h1 align="center">LarpScanMax</h1>

<p align="center">
  A single-file Windows program that checks a PC <b>and</b> the home network it is on,<br>
  then saves one report to the Desktop. No prompts, no setup, nothing uploaded.
</p>

<p align="center">
  <b>Version 0.2.9.1</b> (pre-1.0) &middot; <a href="CHANGELOG.md">Changelog</a> &middot; <a href="ROADMAP.md">Roadmap</a>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6">
  <img alt="Built with" src="https://img.shields.io/badge/built%20with-C%23%20%2B%20PowerShell-E91E8C">
  <img alt="Dependencies" src="https://img.shields.io/badge/dependencies-none-brightgreen">
</p>

---

## Contents

- [Overview](#overview)
- [Scan modes](#scan-modes)
- [What it checks](#what-it-checks)
- [Repository contents](#repository-contents)
- [Building](#building)
- [Adding your own artwork](#adding-your-own-artwork)
- [Running](#running)
- [Sharing the exe](#sharing-the-exe)
- [Requirements](#requirements)
- [Responsible use](#responsible-use)
- [Versioning](#versioning)
- [Notes and limitations](#notes-and-limitations)

## Overview

LarpScanMax is the bigger sibling of LarpScan, the original beta. It adds a **home network scan** next to the PC health and malware scan, and uses a white and pink look. The user opens one program, picks what to scan, and clicks **Run scan**. The program does the rest and writes a single plain-text report to the Desktop to send back. Nothing is emailed or uploaded.

It is two parts packaged together:

- **The app** (`LarpScanMax.cs`) is the window: system-info panel, artwork, progress bar and a simulated terminal.
- **The jobs** are PowerShell scripts that do the real work and report progress to the app: `PcScan.ps1` (PC health and malware) and `NetScan.ps1` (home network).

The build script compiles everything into one `LarpScanMax.exe` using the C# compiler that already ships with Windows.

## Scan modes

| Mode | What runs | Typical time |
|---|---|---|
| PC health + malware | The PC job only | Quick: about 5 to 30 minutes. Full: 1 to 4 hours |
| Home network | The network job only | About 5 to 10 minutes |
| Both (default) | Network first, then the PC job | PC time plus about 10 minutes |

All modes produce one file named after the person and the scan type, for example `Sam - Quick.txt`, `Sam - Net.txt` or `Sam - Net + Full.txt`, with the verdicts at the top. The window asks for the name before the scan starts. If a file with that name already exists, ` (2)`, ` (3)` and so on is added.

## What it checks

**PC job:** a full Microsoft Defender scan with a clean or not-clean verdict; system, hardware, disks and Windows Update; security settings, accounts and remote access; persistence (scheduled tasks, services, startup, WMI, registry); signatures of running programs; installed software and browser extensions; network red flags; cryptominer indicators; recent downloads; backups; and a comparison with the last run.

**Network job** (private networks only):

- **This PC's network:** adapter, address, gateway, DNS servers and network profile.
- **Wi-Fi:** encryption type of the current network (open, WEP, TKIP, WPA2, WPA3) and saved networks that are open or use WEP.
- **Devices:** finds every device with a ping sweep and the ARP table. Names come from the router, then from the devices themselves (Bonjour/mDNS and NetBIOS). A small built-in list labels virtual machines and a few well-known makers. Devices using randomized MAC addresses are flagged.
- **Open ports and services:** checks about 25 common ports on each device and flags risky ones (Telnet, FTP, RDP, VNC, Android ADB, TR-069, MQTT, databases).
- **Router:** whether the admin page uses HTTPS or plain HTTP, whether UPnP is on, DNS servers and a DNS-hijack test, the DHCP server, and duplicate MAC addresses (a sign of ARP spoofing).
- **Changes:** compares with the previous scan of the same network and lists new devices, missing devices and new open ports.

## Repository contents

| File | Purpose |
|---|---|
| `LarpScanMax.cs` | The program: window, mode picker, progress bar, simulated terminal, job runner, report combiner |
| `PcScan.ps1` | Job 1: PC health check and malware scan |
| `NetScan.ps1` | Job 2: home network scan |
| `Build-LarpScanMax.ps1` | Builds everything into one `LarpScanMax.exe` |
| `icon.png`, `icon.ico` | Picture shown in the window and the exe's icon (see [artwork](#adding-your-own-artwork)) |
| `CHANGELOG.md` | History of every change, by version |
| `ROADMAP.md` | The plan for upcoming versions |
| `.gitignore` | Keeps built files, artwork GIFs and scan reports out of git |

## Building

1. Put all the files in one folder.
2. Open PowerShell in that folder and run:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\Build-LarpScanMax.ps1
   ```

3. `LarpScanMax.exe` is created in the same folder.

Nothing needs to be installed. The build uses `csc.exe` from the .NET Framework that ships with Windows. If Windows blocks downloaded files, unblock them first:

```powershell
Get-ChildItem .\* | Unblock-File
```

`icon.ico` in the folder is used as the exe's file icon and the window and taskbar icon.

## Adding your own artwork

The animations are not part of this repository. Place your own next to the code before building. All images are optional: anything missing is skipped and the window shows a plain title instead.

| File | When it shows | Box in the window |
|---|---|---|
| `icon.png` | Always, top left (`logo.png` also works as a fallback name) | Up to 205 x 205 px |
| `sleepy.gif` | On the screen where the scan type is chosen | 555 x 180 px (wide, 3:1) |
| `success.gif` | From 95% until the scan finishes | Same box |
| any other `.gif` | Cycled at random every 20 seconds while the scan runs (`surprised.gif` is also shown if the scan fails) | Same box |
| `icon.ico` | The exe's file icon, the window and taskbar icon, and the face on the admin popup | 16 to 256 px; Windows picks the size |

Notes:

- **GIF size:** wide GIFs around 720 x 240 px (3:1) fit best. Other shapes keep their aspect ratio and leave empty space.
- **Naming:** the build packs every `.gif` in the folder into the exe. The names `sleepy.gif` and `success.gif` are special; everything else joins the scan cycle. `surprised.gif` doubles as the error image if you include one.
- **Colors:** the theme is fixed in code (white background, pink accent `233, 30, 140`). Change `Accent` and `TermGreen` in `LarpScanMax.cs` to re-color the app.
- **Picture:** use a transparent PNG. The built-in logo has a light outline, so it reads on light and dark themes alike.
- **Size:** large GIFs make a large exe, because they are packed inside it.
- **Brand art:** `icon.png` and `icon.ico` are built from `brand/source-art.png` by `brand/make_icons.py`. To change the art, replace `source-art.png` (transparent PNG) and run `python brand/make_icons.py`.

## Running

1. Double-click `LarpScanMax.exe` and approve the administrator prompt.
2. Choose **PC health + malware**, **Home network** or **Both**. When a PC scan is included, also choose **Quick** or **Full** (Quick is the default). Then click **Run scan**.
3. Leave the PC alone until the window closes by itself, about 10 seconds after the report is saved.

Command-line options: `-FullScan` (preselect the full PC scan) and `-SkipDownloads`.

```powershell
.\LarpScanMax.exe -FullScan
```

## Sharing the exe

- Zip the exe and share a cloud link (OneDrive, Google Drive, Dropbox). Email and chat apps often block or rename exe files.
- The exe is not code-signed, so Windows SmartScreen warns that it is unrecognized. Click **More info**, then **Run anyway**.
- Third-party antivirus products may quarantine the file and need to allow it.

## Requirements

- Windows 10 or 11 and an account that can approve an administrator prompt
- Microsoft Defender as the active antivirus (for the malware scan)
- For the network scan: a connection to a private network (home or office LAN)
- The PC plugged in for a full scan

## Responsible use

Only run LarpScanMax on computers and networks you own or have clear permission to check. The network scan only works on private address ranges, only talks to devices on the local network, and never tries passwords or logs in anywhere. It does not upload anything. It saves a report to the local Desktop and small comparison files under `C:\ProgramData\LarpScan\` and `C:\ProgramData\LarpScanMax\`.

## Versioning and roadmap

LarpScanMax is pre-1.0. The version is shown in the window title and at the top of every report, and each release is tagged in git as `larpscanmax-vX.Y.Z`. Every change is listed in the [changelog](CHANGELOG.md). The full plan is in the [roadmap](ROADMAP.md).

### How to read the numbers

A version looks like `0.2.1`: **major.minor.patch**.

- **Minor (the middle number, 0.1 to 0.2):** a themed release that adds or changes features. Each minor version has one theme, listed below.
- **Patch (the last number, 0.1.1 to 0.1.2):** a bug fix, wording fix or small tweak inside the current theme. No new theme.
- **Fourth number (0.2.9 to 0.2.9.1):** a hotfix to a patch, such as docs or branding, with no change to the scans.
- **Major (the first number):** stays at 0 until the official 1.0 release. Until then, LarpScanMax is a pre-release and things may change between versions.
- The original LarpScan is versioned separately and is labelled `0.1.0-beta`.
- Versioning follows [Semantic Versioning](https://semver.org/).

### Roadmap

| Version | Theme | Status |
|---------|-------|--------|
| 0.1.x | Foundation: PC health + malware scan, home network scan, scan picker, Quick/Full option, combined report | Done |
| 0.2 | Big quality-of-life updates | Current (0.2.9.1) |
| 0.3 | Major visual update | Planned |
| 0.4 | More tools and more scans | Planned |
| 0.5 | Optimization | Planned |
| 0.6 | Custom requests | Planned |
| 0.7 / 0.8 / 0.9 | Open slots for things found later that need changing | Planned |
| 1.0 | Official release | Planned |

## Notes and limitations

- The progress bar is an estimate. Defender does not report real scan progress.
- The network scan only lists devices that answer on the local network. Sleeping devices and guest or other networks can be missed. It does not test the router from the internet side.
- Device makers are only labelled for a short built-in list (virtual machines and a few well-known brands). Everything else shows IP, MAC and name where available.
- A full PC scan is disk-heavy and slows older PCs.
- Reports contain details about the scanned PC and network. Do not commit or publish them.
- The code has been written and reviewed but not yet tested end to end on a real network. Expect small fixes after the first runs.
