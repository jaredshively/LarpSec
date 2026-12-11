<#
    Build-LarpScanMax.ps1
    Builds LarpScanMax.exe from the files in this folder. Nothing needs to be installed:
    it uses the C# compiler that already ships with Windows.

    Folder contents:
      LarpScanMax.cs      the program (window, progress bar, fastfetch-style panel)
      PcScan.ps1          job 1: PC health check + malware scan, packed inside the exe
      NetScan.ps1         job 2: home network scan, packed inside the exe
      sleepy.gif          OPTIONAL: shown on the scan-picker screen
      success.gif         OPTIONAL: shown when the scan finishes
      *.gif (any other)   OPTIONAL: cycled at random every 20 seconds during the scan
      icon.png            OPTIONAL: picture shown top-left in the window (logo.png also works)
      icon.ico            OPTIONAL: app icon (exe file + window + taskbar), used if present
      Build-LarpScanMax.ps1  this file

    Run it:  right-click > Run with PowerShell   (or:  powershell -ExecutionPolicy Bypass -File .\Build-LarpScanMax.ps1)
#>
$ErrorActionPreference = 'Stop'
$dir = $PSScriptRoot
if (-not $dir) { $dir = Split-Path -Parent $MyInvocation.MyCommand.Path }
Set-Location $dir

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "Could not find the Windows C# compiler at $csc" }
foreach ($f in 'LarpScanMax.cs', 'PcScan.ps1', 'NetScan.ps1') {
    if (-not (Test-Path (Join-Path $dir $f))) { throw "Missing file: $f (it must be in the same folder as this script)" }
}

# Manifest: makes Windows ask for administrator rights when LarpScanMax.exe starts
$manifest = @'
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3">
    <security>
      <requestedPrivileges>
        <requestedExecutionLevel level="requireAdministrator" uiAccess="false" />
      </requestedPrivileges>
    </security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}" />
    </application>
  </compatibility>
</assembly>
'@
Set-Content -Path (Join-Path $dir 'LarpScanMax.manifest') -Value $manifest -Encoding UTF8

$cscArgs = @(
    '/nologo', '/target:winexe', '/platform:x64', '/optimize+',
    '/out:LarpScanMax.exe',
    '/win32manifest:LarpScanMax.manifest',
    '/reference:System.Windows.Forms.dll', '/reference:System.Drawing.dll', '/reference:System.Management.dll',
    '/resource:PcScan.ps1,PcScan.ps1',
    '/resource:NetScan.ps1,NetScan.ps1'
)
# GIFs: sleepy.gif is shown while choosing a scan, success.gif when it finishes,
# and every other .gif in the folder is cycled at random while the scan runs.
$gifs = Get-ChildItem -Path $dir -Filter '*.gif' -File -ErrorAction SilentlyContinue
$scanCount = 0
foreach ($g in $gifs) {
    $n = $g.Name.ToLower()
    if ($n -eq 'sleepy.gif' -or $n -eq 'success.gif') { $res = $n }
    else { $res = 'scan_' + $n; $scanCount++ }
    $cscArgs += ('/resource:{0},{1}' -f $g.FullName, $res)
    Write-Host ('Including {0} as {1}' -f $g.Name, $res)
}
if (-not ($gifs | Where-Object { $_.Name -ieq 'sleepy.gif' })) { Write-Host 'No sleepy.gif found: the picker screen will show a plain title.' }
if ($scanCount -eq 0) { Write-Host 'No scan GIFs found: the scan screen will keep the sleepy GIF (or a plain title).' }
if (Test-Path (Join-Path $dir 'icon.png')) { $cscArgs += '/resource:icon.png,icon.png'; Write-Host 'Including icon.png (picture in the window)' }
elseif (Test-Path (Join-Path $dir 'logo.png')) { $cscArgs += '/resource:logo.png,logo.png'; Write-Host 'Including logo.png (picture in the window)' }
else { Write-Host 'No icon.png found: the window will show a plain title instead.' }
if (Test-Path (Join-Path $dir 'icon.ico')) {
    # /win32icon = the exe's file icon; /resource = the same icon for the window title bar and taskbar
    $cscArgs += '/win32icon:icon.ico', '/resource:icon.ico,icon.ico'
    Write-Host 'Including icon.ico (exe, window and taskbar icon)'
}
$cscArgs += 'LarpScanMax.cs'

Write-Host 'Building LarpScanMax.exe ...'
& $csc @cscArgs
if ($LASTEXITCODE -ne 0) { throw 'The build failed. Copy the error lines above and send them to Claude.' }

Remove-Item (Join-Path $dir 'LarpScanMax.manifest') -Force -ErrorAction SilentlyContinue
$size = [math]::Round((Get-Item (Join-Path $dir 'LarpScanMax.exe')).Length / 1MB, 1)
Write-Host ''
Write-Host "Done! LarpScanMax.exe ($size MB) is in: $dir" -ForegroundColor Green
Write-Host 'That one file is all your friends need.'
Start-Sleep -Seconds 5
