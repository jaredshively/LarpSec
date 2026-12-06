<#
    Build-LarpScan.ps1
    Builds LarpScan.exe from the files in this folder. Nothing needs to be installed:
    it uses the C# compiler that already ships with Windows.

    Folder contents:
      LarpScan.cs         the program (window, progress bar, fastfetch-style panel)
      LarpScan.ps1        the job (health check + malware scan), packed inside the exe
      loading.gif         OPTIONAL: your GIF, packed inside the exe if present
      Loading2.gif        OPTIONAL: wide GIF shown under the logo and info panel
      icon.ico            OPTIONAL: app icon, used if present
      Build-LarpScan.ps1  this file

    Run it:  right-click > Run with PowerShell   (or:  powershell -ExecutionPolicy Bypass -File .\Build-LarpScan.ps1)
#>
$ErrorActionPreference = 'Stop'
$dir = $PSScriptRoot
if (-not $dir) { $dir = Split-Path -Parent $MyInvocation.MyCommand.Path }
Set-Location $dir

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "Could not find the Windows C# compiler at $csc" }
foreach ($f in 'LarpScan.cs', 'LarpScan.ps1') {
    if (-not (Test-Path (Join-Path $dir $f))) { throw "Missing file: $f (it must be in the same folder as this script)" }
}

# Manifest: makes Windows ask for administrator rights when LarpScan.exe starts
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
Set-Content -Path (Join-Path $dir 'LarpScan.manifest') -Value $manifest -Encoding UTF8

$cscArgs = @(
    '/nologo', '/target:winexe', '/platform:x64', '/optimize+',
    '/out:LarpScan.exe',
    '/win32manifest:LarpScan.manifest',
    '/reference:System.Windows.Forms.dll', '/reference:System.Drawing.dll', '/reference:System.Management.dll',
    '/resource:LarpScan.ps1,LarpScan.ps1'
)
if (Test-Path (Join-Path $dir 'loading.gif')) { $cscArgs += '/resource:loading.gif,loading.gif'; Write-Host 'Including loading.gif' }
else { Write-Host 'No loading.gif found: the window will show a plain title instead.' }
if (Test-Path (Join-Path $dir 'Loading2.gif')) { $cscArgs += '/resource:Loading2.gif,Loading2.gif'; Write-Host 'Including Loading2.gif' }
if (Test-Path (Join-Path $dir 'logo.png')) { $cscArgs += '/resource:logo.png,logo.png'; Write-Host 'Including logo.png' }
else { Write-Host 'No logo.png found: the placeholder logo will be used.' }
if (Test-Path (Join-Path $dir 'icon.ico')) { $cscArgs += '/win32icon:icon.ico'; Write-Host 'Including icon.ico' }
$cscArgs += 'LarpScan.cs'

Write-Host 'Building LarpScan.exe ...'
& $csc @cscArgs
if ($LASTEXITCODE -ne 0) { throw 'The build failed. Copy the error lines above and send them to Claude.' }

Remove-Item (Join-Path $dir 'LarpScan.manifest') -Force -ErrorAction SilentlyContinue
$size = [math]::Round((Get-Item (Join-Path $dir 'LarpScan.exe')).Length / 1MB, 1)
Write-Host ''
Write-Host "Done! LarpScan.exe ($size MB) is in: $dir" -ForegroundColor Green
Write-Host 'That one file is all your friends need.'
Start-Sleep -Seconds 5
