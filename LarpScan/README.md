<p align="center">
  <img src="logo.png" alt="LarpScan logo" width="180">
</p>

<h1 align="center">LarpScan</h1>

<p align="center">
  A single-file Windows program that runs a full PC health check and malware scan,<br>
  then saves a report to the Desktop. No prompts, no setup, nothing uploaded.
</p>

<p align="center">
  <b>Version 0.1.0-beta</b> &middot; <a href="CHANGELOG.md">Changelog</a> &middot; Successor: <a href="../LarpScanMax/">LarpScanMax</a>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6">
  <img alt="Built with" src="https://img.shields.io/badge/built%20with-C%23%20%2B%20PowerShell-5391FE">
  <img alt="Dependencies" src="https://img.shields.io/badge/dependencies-none-brightgreen">
</p>

---

## Contents

- [Overview](#overview)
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

LarpScan is built for checking the health and safety of a friend's or family member's PC without walking them through anything. The person opens one program, confirms they are 18 or older, and clicks **Run scan**. LarpScan does the rest and writes a plain-text report to their Desktop for them to send back. Nothing is emailed or uploaded.

The program is two parts that are packaged together:

- **The app** (`LarpScan.cs`) is the window the user sees: a system-info panel, animations, a progress bar and a simulated terminal.
- **The job** (`LarpScan.ps1`) is the PowerShell script that does all the real work and reports its progress back to the app.

The build script compiles both into a single `LarpScan.exe` using the C# compiler that already ships with Windows.

## What it checks

- **Malware:** a full Microsoft Defender scan by default (a quick scan is available), with a clear clean or not-clean verdict at the top of the report.
- **System:** operating system, hardware, CPU, memory, disks, Windows Update status and uptime.
- **Security posture:** Defender status, firewall, security settings, accounts and remote access.
- **Persistence:** scheduled tasks, services, startup items, WMI and registry autostart locations.
- **Running programs:** digital signature checks on what is running right now.
- **Software:** installed programs, risky software indicators and browser extensions.
- **Network:** listening ports, connections and red flags.
- **Other:** cryptominer indicators, recent files in Downloads, backup and recovery status.
- **Changes:** a comparison with the previous run, so new items stand out.

The report is saved as `LarpScan_<PCNAME>_<date>_<time>.txt` and ends with a PASS, WARN and FAIL summary.

## Repository contents

| File | Purpose |
|---|---|
| `LarpScan.cs` | The program: window, info panel, progress bar, simulated terminal, job launcher |
| `LarpScan.ps1` | The job: every check and the report writer |
| `Build-LarpScan.ps1` | Builds everything into one `LarpScan.exe` |
| `CHANGELOG.md` | History of every change, by version |
| `LarpScan.exe` | Prebuilt program with the author's own artwork packed inside (see [Running](#running)) |
| `logo.png` | Logo shown in the window; the accent color is sampled from it (see [specs](#adding-your-own-artwork)) |
| `.gitignore` | Keeps built files, artwork GIFs and scan reports out of git |

Not included as source files: the animated GIFs (see below). The prebuilt `LarpScan.exe` already contains the author's own artwork, so the source here builds a version without it unless you add your own.

## Building

1. Put all the files in one folder.
2. Open PowerShell in that folder and run:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\Build-LarpScan.ps1
   ```

3. `LarpScan.exe` is created in the same folder.

Nothing needs to be installed. The build uses `csc.exe` from the .NET Framework that ships with Windows. If Windows blocks the downloaded files, unblock them first:

```powershell
Get-ChildItem .\* | Unblock-File
```

An optional `icon.ico` in the folder is used as the exe's icon.

## Adding your own artwork

The animations are not part of this repository. To use your own, place them next to the code before building. All three images are optional: anything missing is skipped and the window shows a plain title or the default look instead.

| File | Where it appears | Box in the window | Recommended size |
|---|---|---|---|
| `logo.png` | Top left, next to the info panel | 230 px wide, up to 235 px tall | Square PNG, 512 x 512 px or larger, transparent background |
| `loading.gif` | Top right | 330 x 390 px | Animated GIF, portrait, about 660 x 780 px (2x for sharpness) |
| `Loading2.gif` | Banner under the logo and info panel, centered | 579 x 147 px | Animated GIF, wide, 1158 x 294 px (2x for sharpness) |
| `icon.ico` | The exe's file icon | Windows picks the size | `.ico` containing 16, 32, 48 and 256 px sizes |

Notes:

- **Scaling:** images keep their aspect ratio and are shrunk to fit their box, so other sizes work but may leave empty space or look soft if they are small.
- **Accent color:** the blue (or any color) of the progress bar, labels, button and terminal text is sampled from `logo.png`. A logo with a strong, saturated color gives the best result. If none is found, the program falls back to a default blue.
- **File names:** use these exact names. They are matched by name at build time.
- **File size:** large GIFs make a large exe, because they are packed inside it. A 12 MB GIF adds about 12 MB.
- **Where they go:** put them in the same folder as `Build-LarpScan.ps1`. The `.gitignore` keeps GIFs out of git.

## Running

1. Double-click `LarpScan.exe` and approve the administrator prompt.
2. Confirm you are 18 or older, then click **Run scan**.
3. Leave the PC alone until the window closes by itself, about 10 seconds after the report is saved.

A full scan takes about 1 to 4 hours. A quick scan takes about 20 to 30 minutes.

| Option | Effect |
|---|---|
| `-QuickScan` | Quick Defender scan instead of a full scan |
| `-SkipDownloads` | Skips the Downloads folder check |
| `-OfflineScan` | Schedules a Defender offline scan at the end |

Example:

```powershell
.\LarpScan.exe -QuickScan
```

## Sharing the exe

- Zip the exe and share it through a cloud link (OneDrive, Google Drive, Dropbox). Email and chat apps often block or rename exe files.
- The exe is not code-signed, so Windows SmartScreen will warn that it is unrecognized. Click **More info**, then **Run anyway**.
- Third-party antivirus products may quarantine the file and need to allow it.

## Requirements

- Windows 10 or 11
- An account that can approve an administrator prompt
- Microsoft Defender as the active antivirus (the malware scan relies on it)
- The PC plugged in for the duration of a full scan

## Responsible use

Only run LarpScan on computers you own or have clear permission to check. The program is transparent about what it does: it reads system information, writes a report to the local Desktop, and a small comparison file to `C:\ProgramData\LarpScan\`. It does not upload files or send data anywhere.

## Versioning

LarpScan is in **beta** and follows [Semantic Versioning](https://semver.org/). The version is shown in the window title and in every report header, and each release is tagged in git as `larpscan-vX.Y.Z`. Every change is listed in the [changelog](CHANGELOG.md).

## Notes and limitations

- The progress bar is an estimate based on how far through the list of checks the job is. Defender does not report real scan progress.
- A full scan is disk-heavy and slows older PCs, so run it when the PC is not needed.
- Scan reports contain details about the scanned PC. Do not commit or publish them.
- The scripts have been tested only on the author's machine so far.
