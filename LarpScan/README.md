<h1 align="center">LarpScan</h1>

<p align="center">
  A single-file Windows program that runs a full PC health check and malware scan,<br>
  then saves a report to the Desktop. No prompts, no setup, nothing uploaded.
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
| `logo.png` | Logo shown in the window; the accent color is sampled from it |
| `.gitignore` | Keeps built files, artwork GIFs and scan reports out of git |

Not included: the animated GIFs (see below).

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

The animations are not part of this repository. To use your own, place them next to the code before building:

| File | Where it appears |
|---|---|
| `loading.gif` | Right side of the window |
| `Loading2.gif` | Wide banner under the logo and info panel (1158 x 294 px works well) |

Both are optional. Anything missing is skipped and the window shows a plain title instead. The files are packed inside the exe at build time, so only the exe needs to be shared.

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

## Notes and limitations

- The progress bar is an estimate based on how far through the list of checks the job is. Defender does not report real scan progress.
- A full scan is disk-heavy and slows older PCs, so run it when the PC is not needed.
- Scan reports contain details about the scanned PC. Do not commit or publish them.
- The scripts have been tested only on the author's machine so far.
