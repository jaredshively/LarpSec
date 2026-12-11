<#
    PcScan.ps1  (the PC "job" inside LarpScanMax)
    Runs the full health check and malware scan and saves a text report to the Desktop.
    Collects health/config data only: no files, browsing history, or passwords.
    Works on Windows PowerShell 5.1 and PowerShell 7.

    Normally this script is started by LarpScanMax.exe, which shows the window and progress bar
    and passes -ProgressFile so the window can follow along. You can also run it by itself
    in a console. Switches: -QuickScan  -SkipDownloads  -OfflineScan  -OutDir <folder>
#>
param([string]$OutDir, [switch]$QuickScan, [switch]$SkipDownloads, [switch]$OfflineScan, [string]$ProgressFile)
# Full Defender scan is the default. Use -QuickScan for a faster, partial scan.
$FullScan = -not $QuickScan

$ErrorActionPreference = 'SilentlyContinue'
$ScriptVersion = '0.2.9.3 (part of LarpScanMax)'
$startTime = Get-Date

# --- Where to save (resolve the real user's Desktop BEFORE elevating) ---
if (-not $OutDir) { $OutDir = [Environment]::GetFolderPath('Desktop') }
if (-not (Test-Path $OutDir)) { $OutDir = $env:TEMP }

# --- The app that started this script (LarpScanMax.exe), so checks can skip it ---
$script:SelfPid = $null; $script:SelfPath = $null
try {
    $script:SelfPid  = [int](Get-CimInstance Win32_Process -Filter "ProcessId=$PID" -ErrorAction Stop).ParentProcessId
    $script:SelfPath = (Get-Process -Id $script:SelfPid -ErrorAction Stop).Path
} catch { $script:SelfPid = $null; $script:SelfPath = $null }
# SHA256 of the running app. Anything else named LarpScanMax is compared against this, never trusted by name.
$script:SelfHash = $null
if ($script:SelfPath -and [IO.Path]::GetFileName($script:SelfPath) -match '^LarpScanMax') {
    try { $script:SelfHash = (Get-FileHash -LiteralPath $script:SelfPath -Algorithm SHA256 -ErrorAction Stop).Hash } catch { $script:SelfHash = $null }
}

# --- Self-elevate (one Windows "Yes" prompt is unavoidable) ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $ProgressFile) {
    try {
        $exe = (Get-Process -Id $PID).Path
        Start-Process -FilePath $exe -Verb RunAs -ErrorAction Stop -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -OutDir `"$OutDir`"$(if ($QuickScan) { ' -QuickScan' })$(if ($SkipDownloads) { ' -SkipDownloads' })$(if ($OfflineScan) { ' -OfflineScan' })"
        exit
    } catch {
        # Elevation declined: continue without admin; some checks will be limited.
    }
}

$stamp    = Get-Date -Format 'yyyy-MM-dd_HHmm'
$ReportPath = Join-Path $OutDir "LarpScan_${env:COMPUTERNAME}_$stamp.txt"

$script:Summary = New-Object System.Collections.ArrayList
$script:Body    = New-Object System.Collections.ArrayList

function Add-Result($Status, $Name, $Detail) {
    [void]$script:Summary.Add([pscustomobject]@{ Status = $Status; Name = $Name; Detail = $Detail })
}
function Add-Section($Title) {
    [void]$script:Body.Add('')
    [void]$script:Body.Add(('=' * 70))
    [void]$script:Body.Add("  $Title")
    [void]$script:Body.Add(('=' * 70))
}
function Add-Line($Text)  { [void]$script:Body.Add([string]$Text) }
function Add-Table($Obj, [int]$Width = 220)  {
    $txt = ($Obj | Format-Table -AutoSize -Wrap | Out-String -Width $Width).TrimEnd()
    if ($txt) { [void]$script:Body.Add($txt) } else { [void]$script:Body.Add('(none)') }
}
# ---- Progress reporting for the loading window ----
# Each check has a weight (roughly how long it takes). The malware scan gets most of the bar.
$script:ProgressFile = $ProgressFile
$script:StepPlan = @(
    @{ M = 'System information';     W = 1; T = 'Checking system information...' },
    @{ M = 'CPU and memory';         W = 1; T = 'Checking CPU and memory...' },
    @{ M = 'Disks';                  W = 1; T = 'Checking disks...' },
    @{ M = 'Windows Update';         W = 3; T = 'Checking Windows Update...' },
    @{ M = 'Security';               W = 1; T = 'Checking security basics...' },
    @{ M = 'Malware scan';           W = 70; T = 'Scanning for malware...' },
    @{ M = 'Microsoft Defender';     W = 1; T = 'Reviewing Defender settings and history...' },
    @{ M = 'Event logs';             W = 2; T = 'Reading system error logs...' },
    @{ M = 'Services';               W = 1; T = 'Checking services...' },
    @{ M = 'Network';                W = 1; T = 'Testing the network connection...' },
    @{ M = 'Startup items';          W = 1; T = 'Listing startup programs and software...' },
    @{ M = 'Persistence';            W = 3; T = 'Checking for hidden auto-start items...' },
    @{ M = 'Checking signatures';    W = 3; T = 'Verifying running programs...' },
    @{ M = 'Risky and remote';       W = 1; T = 'Looking for risky and remote-access software...' },
    @{ M = 'Browser extensions';     W = 1; T = 'Reviewing browser extensions...' },
    @{ M = 'Security settings';      W = 1; T = 'Checking security settings...' },
    @{ M = 'Accounts and remote';    W = 1; T = 'Checking accounts and remote access...' },
    @{ M = 'Network red flags';      W = 2; T = 'Looking for network red flags...' },
    @{ M = 'Sampling CPU';           W = 1; T = 'Watching for hidden miners...' },
    @{ M = 'Downloads folder';       W = 2; T = 'Reviewing the Downloads folder...' },
    @{ M = 'Backup and recovery';    W = 1; T = 'Checking backups...' },
    @{ M = 'Comparing with';         W = 1; T = 'Comparing with the last check...' },
    @{ M = 'Writing report';         W = 1; T = 'Writing your report...' }
)
$script:StepPos = 0; $script:CurBase = 0.0; $script:CurW = 1.0; $script:PlanTotal = 0.0
foreach ($e in $script:StepPlan) {
    if ($e.M -eq 'Malware scan')     { if ($FullScan) { $e.W = 70 } else { $e.W = 8 } }
    if ($e.M -eq 'Downloads folder') { if ($SkipDownloads) { $e.W = 0 } }
    $script:PlanTotal += $e.W
}

function Set-Progress([double]$Pct, [string]$Text) {
    if (-not $script:ProgressFile) { return }
    $v = [math]::Max(0.0, [math]::Min(99.0, $Pct))
    try { [IO.File]::WriteAllText($script:ProgressFile, ('{0}|{1}' -f $v.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture), $Text)) } catch {}
}
function Set-Done {
    if (-not $script:ProgressFile) { return }
    try { [IO.File]::WriteAllText($script:ProgressFile, '100.0|DONE|') } catch {}
}
function Get-ScanFraction([double]$Elapsed, [double]$Expected) {
    # Estimated, never freezes: reaches 90% at the expected time, then creeps toward 99%
    if ($Elapsed -lt $Expected) { return 0.90 * $Elapsed / $Expected }
    return 0.90 + 0.09 * (1 - [math]::Exp(-($Elapsed - $Expected) / $Expected))
}

function Step($Msg) {
    Write-Host "  [..] $Msg" -ForegroundColor Cyan
    for ($i = $script:StepPos; $i -lt $script:StepPlan.Count; $i++) {
        if ($Msg -like "$($script:StepPlan[$i].M)*") {
            $base = 0.0
            for ($j = 0; $j -lt $i; $j++) { $base += $script:StepPlan[$j].W }
            $script:CurBase = $base / $script:PlanTotal * 100
            $script:CurW    = $script:StepPlan[$i].W / $script:PlanTotal * 100
            $script:StepPos = $i + 1
            Set-Progress $script:CurBase $script:StepPlan[$i].T
            break
        }
    }
}

# ---- Helpers used by the extended checks ----
$script:SigCache = @{}
$script:SigError = $null
$script:Snap = @{ Startup = @(); Tasks = @(); Services = @(); Apps = @(); Users = @(); Admins = @(); Extensions = @(); Listening = @() }

# Maps each installed Store/system app folder to how its package is signed (Store, System, Developer, None)
$script:AppxKinds = $null
function Get-AppxKind([string]$Root) {
    if ($null -eq $script:AppxKinds) {
        $script:AppxKinds = @{}
        try {
            foreach ($pk in @(Get-AppxPackage -AllUsers -ErrorAction Stop)) {
                if ($pk.InstallLocation) { $script:AppxKinds[$pk.InstallLocation.TrimEnd('\').ToLower()] = [string]$pk.SignatureKind }
            }
        } catch { Write-Verbose 'Get-AppxPackage failed' }
    }
    $k = $Root.TrimEnd('\').ToLower()
    if ($script:AppxKinds.ContainsKey($k)) { return $script:AppxKinds[$k] }
    return ''
}

function Get-Sig([string]$Path) {
    if (-not $Path) { return [pscustomobject]@{ Status = 'Unknown'; Signer = '' } }
    if ($script:SigCache.ContainsKey($Path)) { return $script:SigCache[$Path] }
    $r = $null
    try {
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            $s = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
            $signer = ''
            if ($s.SignerCertificate -and $s.SignerCertificate.Subject -match 'CN=("[^"]+"|[^,]+)') { $signer = $Matches[1].Trim('"') }
            $r = [pscustomobject]@{ Status = [string]$s.Status; Signer = $signer }
            # Microsoft Store apps are signed as a whole package, not file by file, so Windows reports their
            # files as NotSigned. Trust them when Windows lists the package as a Store or system package.
            if ($r.Status -eq 'NotSigned' -and $Path -match '^(.*\\WindowsApps\\[^\\]+)\\') {
                $kind = Get-AppxKind $Matches[1]
                if ($kind -in 'Store', 'System') { $r = [pscustomobject]@{ Status = 'Valid'; Signer = "Microsoft Store package ($kind)" } }
            }
        } else { $r = [pscustomobject]@{ Status = 'Missing'; Signer = '' } }
    } catch {
        $r = [pscustomobject]@{ Status = 'Error'; Signer = '' }
        if (-not $script:SigError) { $script:SigError = $_.Exception.Message }   # kept for the report
    }
    $script:SigCache[$Path] = $r
    return $r
}

function Get-ExePath([string]$Cmd) {
    if (-not $Cmd) { return $null }
    $c = [Environment]::ExpandEnvironmentVariables($Cmd.Trim())
    $p = $null
    if     ($c -match '^"([^"]+)"') { $p = $Matches[1] }
    elseif ($c -match '^([A-Za-z]:\\.+?\.(exe|dll|bat|cmd|ps1|vbs|js|msi|scr|com|cpl|jar|hta))(\s|$)') { $p = $Matches[1] }
    else   { $p = ($c -split '\s+')[0] }
    if ($p -and -not [IO.Path]::IsPathRooted($p)) {
        $g = Get-Command $p -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($g -and $g.Source) { $p = $g.Source }
    }
    return $p
}

# Apps such as OneDrive keep each version in its own folder (...\OneDrive\26.218.1108.0006\...), so every update
# made the same task or startup entry look new. Version-number folders are replaced with * before comparing.
# Store apps put the version inside the package folder name (WindowsApps\Claude_19.9903.0.0_x64__pzs...), so that part too.
function Get-StableKey([string]$Text) {
    return ($Text -replace '(?<=\\|/)v?\d+(\.\d+){2,}(?=\\|/)', '*' -replace '(?<=\\|/)app-\d+(\.\d+)+(?=\\|/)', 'app-*' -replace '(\\WindowsApps\\[^\\_]+)_\d+(\.\d+)+_', '$1_*_')
}

function Test-UserPath([string]$P) {
    return [bool]($P -and $P -match '\\Users\\|\\ProgramData\\|\\Temp\\|\\AppData\\|\\Downloads\\|\\Public\\')
}

# A detection inside an archive or disk image (ISO, ZIP, VHDX...) is a stored file, not a running program.
# Defender reports these as "containerfile:<archive>" plus "file:<archive>-><path inside it>".
function Test-ContainedDetection($Resources) {
    $files = @($Resources | Where-Object { $_ -match '^file:_' })
    if ($files.Count -eq 0) { return $false }
    foreach ($f in $files) {
        if ($f -notmatch '\.(iso|img|vhd|vhdx|vmdk|ova|zip|7z|rar|tar|gz|tgz|xz|bz2|cab)->') { return $false }
    }
    return $true
}
function Get-ContainerFiles($Detections) {
    $list = @()
    foreach ($d in $Detections) {
        foreach ($r in @($d.Resources)) { if ($r -match '^containerfile:_(.+)$') { $list += $Matches[1].Trim() } }
    }
    return @($list | Sort-Object -Unique)
}

function Get-Reg([string]$Path, [string]$Name) {
    $v = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
    if ($v) { return $v.$Name } else { return $null }
}

function Test-PrivateIP([string]$Ip) {
    return [bool]($Ip -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|127\.|169\.254\.|0\.0\.0\.0|::1|::|fe80|fc|fd)')
}

Clear-Host
Write-Host ''
if ($FullScan) {
    Write-Host '  Running PC health check with a FULL malware scan. This usually takes 1-4 hours.' -ForegroundColor Green
    Write-Host '  Please leave the PC plugged in and do not shut it down until it finishes.' -ForegroundColor Green
    # Keep Windows from going to sleep while the script runs (screen may still turn off)
    try {
        Add-Type -Namespace Win32 -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
        [void][Win32.Power]::SetThreadExecutionState(0x80000001)
    } catch {}
} else {
    Write-Host '  Running PC health check. This takes about 10-20 minutes (includes a malware scan).' -ForegroundColor Green
}
Write-Host '  Please leave this window open. It will close on its own.' -ForegroundColor Green
Write-Host ''

# ---------------------------------------------------------------- SYSTEM
Step 'System information'
Add-Section 'SYSTEM'
try {
    $os   = Get-CimInstance Win32_OperatingSystem
    $cs   = Get-CimInstance Win32_ComputerSystem
    $bios = Get-CimInstance Win32_BIOS
    $up   = (Get-Date) - $os.LastBootUpTime
    Add-Line "Computer name : $env:COMPUTERNAME"
    Add-Line "User          : $env:USERNAME"
    # Self-built PCs often keep the motherboard maker's placeholder text instead of a real name or serial
    $oemRx = '^\s*(To Be Filled By O\.E\.M\.|System manufacturer|System Product Name|System Serial Number|Default string|O\.E\.M\.|None|0+)?\s*$'
    $model = (@($cs.Manufacturer, $cs.Model) | Where-Object { [string]$_ -notmatch $oemRx } | Select-Object -Unique) -join ' '
    if (-not $model) { $model = '(not set by the maker; common on self-built PCs)' }
    $serial = [string]$bios.SerialNumber
    if ($serial -match $oemRx) { $serial = '(not set by the maker)' }
    Add-Line "Model         : $model"
    Add-Line "Serial        : $serial"
    Add-Line "Windows       : $($os.Caption) (build $($os.BuildNumber), version $($os.Version))"
    Add-Line "Last boot     : $($os.LastBootUpTime)"
    Add-Line ("Uptime        : {0} days, {1} hours" -f $up.Days, $up.Hours)
    Add-Line "Run as admin  : $isAdmin"
    if (-not $isAdmin) { Add-Result 'FAIL' 'Run as administrator' 'Not run as administrator, so many checks could not run (signatures, restore points, Defender exclusions, saved comparisons). Run LarpScanMax again and click Yes on the Windows prompt.' }

    if ($up.Days -ge 14) { Add-Result 'WARN' 'Uptime' "$($up.Days) days since last restart" }
    else                 { Add-Result 'PASS' 'Uptime' "$($up.Days) days since last restart" }

    $pending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
               (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
               ($null -ne (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue).PendingFileRenameOperations)
    Add-Line "Reboot pending: $pending"
    if ($pending) { Add-Result 'WARN' 'Pending reboot' 'A restart is waiting to finish updates/installs' }
    else          { Add-Result 'PASS' 'Pending reboot' 'None' }
} catch { Add-Result 'WARN' 'System info' 'Could not read system information' }

# ---------------------------------------------------------------- CPU / RAM
Step 'CPU and memory'
Add-Section 'CPU AND MEMORY'
try {
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    Add-Line "CPU           : $($cpu.Name.Trim())"
    Add-Line "Cores/Threads : $($cpu.NumberOfCores) / $($cpu.NumberOfLogicalProcessors)"
    $load = [math]::Round((Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average, 0)
    Add-Line "CPU load now  : $load %"
    if ($load -ge 90) { Add-Result 'WARN' 'CPU load' "$load % right now" } else { Add-Result 'PASS' 'CPU load' "$load % right now" }

    $totalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $freeGB  = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    $usedPct = [math]::Round((1 - ($os.FreePhysicalMemory / $os.TotalVisibleMemorySize)) * 100, 0)
    Add-Line "RAM           : $totalGB GB total, $freeGB GB free ($usedPct % used)"
    if     ($usedPct -ge 90) { Add-Result 'FAIL' 'Memory' "$usedPct % used" }
    elseif ($usedPct -ge 80) { Add-Result 'WARN' 'Memory' "$usedPct % used" }
    else                     { Add-Result 'PASS' 'Memory' "$usedPct % used ($totalGB GB total)" }
} catch { Add-Result 'WARN' 'CPU/Memory' 'Could not read CPU/memory' }

# ---------------------------------------------------------------- DISKS
Step 'Disks'
Add-Section 'DISKS'
try {
    $vols = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3'
    $rows = foreach ($v in $vols) {
        $pctFree = if ($v.Size) { [math]::Round(($v.FreeSpace / $v.Size) * 100, 0) } else { 0 }
        [pscustomobject]@{
            Drive   = $v.DeviceID
            SizeGB  = [math]::Round($v.Size / 1GB, 1)
            FreeGB  = [math]::Round($v.FreeSpace / 1GB, 1)
            PctFree = $pctFree
        }
        if     ($pctFree -lt 10) { Add-Result 'FAIL' "Disk space $($v.DeviceID)" "$pctFree % free" }
        elseif ($pctFree -lt 20) { Add-Result 'WARN' "Disk space $($v.DeviceID)" "$pctFree % free" }
        else                     { Add-Result 'PASS' "Disk space $($v.DeviceID)" "$pctFree % free" }
    }
    Add-Table $rows

    Add-Line ''
    Add-Line 'Physical disk health:'
    $pd = Get-PhysicalDisk
    if ($pd) {
        Add-Table ($pd | Select-Object FriendlyName, MediaType, @{n='SizeGB';e={[math]::Round($_.Size/1GB,0)}}, HealthStatus, OperationalStatus)
        foreach ($d in $pd) {
            if ($d.HealthStatus -ne 'Healthy') { Add-Result 'FAIL' "Disk health: $($d.FriendlyName)" "$($d.HealthStatus)" }
            else                               { Add-Result 'PASS' "Disk health: $($d.FriendlyName)" 'Healthy' }
        }
    } else { Add-Line '(not available)' }
} catch { Add-Result 'WARN' 'Disks' 'Could not read disk information' }

# ---------------------------------------------------------------- UPDATES
Step 'Windows Update (this can take a minute)'
Add-Section 'WINDOWS UPDATE'
try {
    $hf = Get-HotFix | Where-Object InstalledOn | Sort-Object InstalledOn -Descending
    if ($hf) {
        $last = $hf[0].InstalledOn
        # InstalledOn is a date with no time and Windows sometimes stamps it in UTC, so it can be
        # tomorrow's date in the evening. Count whole calendar days (no rounding) and never go below 0.
        if ($last.Date -gt (Get-Date).Date) { $last = (Get-Date).Date }
        $age  = [int][math]::Floor(((Get-Date).Date - $last.Date).TotalDays)
        Add-Line "Last update installed: $($last.ToString('yyyy-MM-dd')) ($age days ago)"
        Add-Line 'Recent updates:'
        Add-Table ($hf | Select-Object -First 8 HotFixID, Description, InstalledOn)
        if     ($age -gt 90) { Add-Result 'FAIL' 'Windows Update age' "Last update $age days ago" }
        elseif ($age -gt 45) { Add-Result 'WARN' 'Windows Update age' "Last update $age days ago" }
        else                 { Add-Result 'PASS' 'Windows Update age' "Last update $age days ago" }
    } else { Add-Line 'No update history found.'; Add-Result 'WARN' 'Windows Update age' 'No update history found' }

    $session  = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    $result   = $searcher.Search('IsInstalled=0 and IsHidden=0')
    $count    = $result.Updates.Count
    Add-Line ''
    Add-Line "Pending updates: $count"
    foreach ($u in $result.Updates) { Add-Line "  - $($u.Title)" }
    if ($count -gt 0) { Add-Result 'WARN' 'Pending updates' "$count update(s) waiting" }
    else              { Add-Result 'PASS' 'Pending updates' 'None' }
} catch { Add-Line 'Could not query Windows Update.'; Add-Result 'WARN' 'Pending updates' 'Could not query Windows Update' }

# ---------------------------------------------------------------- SECURITY
Step 'Security'
Add-Section 'SECURITY'
try {
    $av = Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct
    if ($av) { Add-Line ("Antivirus registered: " + (($av | ForEach-Object { $_.displayName }) -join ', ')) }

    $mp = Get-MpComputerStatus
    if (-not $mp -and -not $av) { Add-Result 'FAIL' 'Antivirus' 'No antivirus detected' }
    elseif (-not $mp)           { Add-Result 'PASS' 'Antivirus' 'Third-party antivirus registered (Defender details unavailable)' }

    Add-Line ''
    Add-Line 'Firewall:'
    $fw = Get-NetFirewallProfile
    Add-Table ($fw | Select-Object Name, Enabled)
    foreach ($p in $fw) {
        if (-not $p.Enabled) { Add-Result 'WARN' "Firewall ($($p.Name))" 'Disabled' }
    }
    if ($fw -and -not ($fw | Where-Object { -not $_.Enabled })) { Add-Result 'PASS' 'Firewall' 'All profiles enabled' }

    Add-Line ''
    Add-Line 'BitLocker:'
    $bl = Get-BitLockerVolume
    if ($bl) { Add-Table ($bl | Select-Object MountPoint, VolumeStatus, ProtectionStatus, EncryptionPercentage) }
    else     { Add-Line '(not available on this edition or not run as admin)' }
} catch { Add-Result 'WARN' 'Security' 'Could not read some security info' }

# ---------------------------------------------------------------- MALWARE SCAN
$script:MalwareVerdict = 'NOT SCANNED'
if ($FullScan) { $scanType = 'FullScan';  $scanLabel = 'full scan';  $limitSec = 6 * 3600 }
else           { $scanType = 'QuickScan'; $scanLabel = 'quick scan'; $limitSec = 1500 }
Step "Malware scan: updating definitions, then running a Defender $scanLabel"
Add-Section 'MALWARE SCAN'
try {
    $mp0 = Get-MpComputerStatus
    if (-not $mp0 -or -not $mp0.AntivirusEnabled -or $mp0.AMRunningMode -notin 'Normal', $null, '') {
        $script:MalwareVerdict = 'NOT SCANNED - Defender is not the active antivirus on this PC'
        Add-Line 'Defender is not the active antivirus, so no scan was run.'
        Add-Line 'A third-party antivirus is likely managing protection; its status is listed in the SECURITY section.'
    } else {
        # 1. Get the newest definitions first
        Add-Line 'Updating Defender definitions...'
        try { Update-MpSignature -ErrorAction Stop; Add-Line 'Definitions updated.' } catch { Add-Line 'Definition update failed or unavailable (scanning with existing definitions).' }

        # 2. Quick scan, with a 25-minute limit and a live timer
        $scanStart = Get-Date
        Add-Line "Scan type          : $scanLabel"
        Add-Line "Scan started       : $scanStart"
        $job = Start-Job -ScriptBlock { param($t) Start-MpScan -ScanType $t } -ArgumentList $scanType
        # Estimate how long the scan will take from how much data is on the disks
        $usedGB = ((Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object { $_.Size - $_.FreeSpace } | Measure-Object -Sum).Sum) / 1GB
        if ($FullScan) { $expectedSec = [math]::Max(1200, [math]::Min(18000, $usedGB * 12)) } else { $expectedSec = 480 }
        while ($job.State -eq 'Running' -and ((Get-Date) - $scanStart).TotalSeconds -lt $limitSec) {
            $el = ((Get-Date) - $scanStart).TotalSeconds
            $m  = [int]($el / 60)
            Write-Host ("`r  [..] Scanning... {0} min elapsed " -f $m) -NoNewline -ForegroundColor Cyan
            Set-Progress ($script:CurBase + (Get-ScanFraction $el $expectedSec) * $script:CurW) ("Scanning for malware ({0} min so far). This is the long part..." -f $m)
            Start-Sleep -Seconds 3
        }
        Write-Host ''
        $finished = ($job.State -eq 'Completed')
        if (-not $finished) { try { Stop-MpScan -ErrorAction SilentlyContinue } catch {}; Stop-Job $job -ErrorAction SilentlyContinue }
        Remove-Job $job -Force -ErrorAction SilentlyContinue
        Add-Line "Scan finished      : $(Get-Date)  (completed normally: $finished)"

        # 3. What did it find?
        Start-Sleep -Seconds 3
        $found    = @(Get-MpThreatDetection | Where-Object { $_.InitialDetectionTime -ge $scanStart.AddMinutes(-1) })
        $active   = @(Get-MpThreat | Where-Object { $_.IsActive })
        # Split what was found: files stored inside archives/disk images vs. files on the live system
        $inArchive = @($found  | Where-Object { Test-ContainedDetection $_.Resources })
        $onSystem  = @($found  | Where-Object { -not (Test-ContainedDetection $_.Resources) })
        $failed    = @($onSystem | Where-Object { -not $_.ActionSuccess })
        $activeSys = @($active | Where-Object { -not (Test-ContainedDetection $_.Resources) })
        $containers = @(Get-ContainerFiles $inArchive)
        $names    = @{}; foreach ($t in (Get-MpThreat)) { $names[$t.ThreatID] = $t.ThreatName }

        if ($found.Count) {
            Add-Line ''
            Add-Line 'Threats found during this scan:'
            Add-Table ($found | Select-Object @{n='Threat';e={ $names[$_.ThreatID] }}, ActionSuccess,
                @{n='Where';e={ if (Test-ContainedDetection $_.Resources) { 'in archive' } else { 'ON SYSTEM' } }},
                @{n='Resource';e={ ($_.Resources -join '; ') }})
        }
        Add-Line ''
        Add-Line "Threats found this scan : $($found.Count)  ($($onSystem.Count) on the system, $($inArchive.Count) inside archives/disk images)"
        Add-Line "Active threats remaining: $($activeSys.Count) on the system, $($active.Count - $activeSys.Count) inside archives/disk images"

        if ($containers.Count) {
            Add-Line ''
            Add-Line 'Archive / disk-image files that contain flagged items (stored files, not running programs):'
            foreach ($c in $containers) {
                $n = @($inArchive | Where-Object { @($_.Resources) -contains "containerfile:_$c" }).Count
                Add-Line "  $c  ($n detection(s))"
                if ($c -match 'kali|parrot|blackarch|pentoo|remnux|backbox|samurai') {
                    Add-Line '    Looks like a security/pen-testing image. These are expected to trigger antivirus.'
                    Add-Line '    Check its SHA256 against the official download page, or delete it if you no longer need it.'
                } else {
                    Add-Line '    Do not open or extract this file. If you do not recognize it, delete it.'
                }
            }
            Add-Line 'Nothing in these files is running or installed. Mounting or extracting one would put the flagged files on the disk.'
        }

        if (-not $finished)                          { $script:MalwareVerdict = 'INCOMPLETE - scan did not finish in time; re-run' }
        elseif ($activeSys.Count -gt 0 -or $failed.Count -gt 0) { $script:MalwareVerdict = 'NOT CLEAN - active threat(s) found, cleanup failed' }
        elseif ($onSystem.Count -gt 0)               { $script:MalwareVerdict = 'THREATS FOUND AND REMOVED - change passwords' + $(if (-not $FullScan) { '; run a full scan' }) }
        elseif ($inArchive.Count -gt 0)              { $script:MalwareVerdict = "ARCHIVE REVIEW - $($inArchive.Count) flagged item(s) stored inside $($containers.Count) archive/disk-image file(s); nothing found running or installed" }
        else                                         { $script:MalwareVerdict = 'CLEAN - no malware detected' }
    }
} catch {
    $script:MalwareVerdict = 'UNKNOWN - scan could not be completed'
    Add-Line "Scan error: $($_.Exception.Message)"
}

# Extra indicators (not definitive; shown for review)
Add-Line ''
Add-Line 'Suspicious-location indicators (programs running or starting from Temp/Downloads/Public):'
try {
    $bad = '\\Temp\\|\\Downloads\\|\\Users\\Public\\|\\AppData\\Local\\Temp\\'
    # LarpScanMax.exe (the parent of this script) is often run straight from Downloads; do not flag it
    $selfIds = @($PID)
    if ($script:SelfPid) { $selfIds += $script:SelfPid }
    # Another LarpScanMax process is only skipped when its file hash matches the running app
    $hashCache = @{}
    $sameAsSelf = {
        param([string]$Path)
        if (-not $script:SelfHash -or -not $Path) { return $false }
        if (-not $hashCache.ContainsKey($Path)) {
            $hashCache[$Path] = try { (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash } catch { $null }
        }
        return ($hashCache[$Path] -eq $script:SelfHash)
    }
    $procs = @(Get-Process | Where-Object { $_.Path -and $_.Path -match $bad -and $selfIds -notcontains $_.Id -and -not (& $sameAsSelf $_.Path) } | Select-Object Name, Id, Path)
    if ($script:SelfPath) {
        Add-Line "This app: process $($script:SelfPid), $($script:SelfPath)"
        Add-Line "  SHA256 $(if ($script:SelfHash) { $script:SelfHash } else { 'unknown' })  (compare with the hash published for LarpScanMax)"
    }

    # Anything else named LarpScanMax (running, or as a file in the usual user folders) must have the
    # same SHA256 as the app that is running. A different hash is an old copy or something posing as it.
    $lsmOdd = @()
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^LarpScanMax' -and $_.Id -ne $script:SelfPid })) {
        if (-not $p.Path) { $lsmOdd += [pscustomobject]@{ Kind = 'Running'; Path = "(process $($p.Id), path hidden)"; SHA256 = 'unknown' }; continue }
        if (-not (& $sameAsSelf $p.Path)) { $lsmOdd += [pscustomobject]@{ Kind = 'Running'; Path = $p.Path; SHA256 = $hashCache[$p.Path] } }
    }
    $lsmRoots = @()
    foreach ($u in @(Get-ChildItem 'C:\Users' -Directory -Force -ErrorAction SilentlyContinue)) {
        foreach ($sub in 'Downloads', 'Desktop', 'Documents', 'OneDrive', 'AppData\Local\Temp') { $lsmRoots += (Join-Path $u.FullName $sub) }
    }
    $lsmFiles = @(foreach ($r in $lsmRoots) {
        if (Test-Path -LiteralPath $r) { Get-ChildItem -LiteralPath $r -Recurse -Depth 4 -File -Filter 'LarpScanMax*.exe' -Force -ErrorAction SilentlyContinue }
    })
    $lsmSame = 0
    foreach ($f in @($lsmFiles | Sort-Object FullName -Unique)) {
        if ($script:SelfPath -and $f.FullName -eq $script:SelfPath) { continue }
        if (& $sameAsSelf $f.FullName) { $lsmSame++ } else { $lsmOdd += [pscustomobject]@{ Kind = 'File'; Path = $f.FullName; SHA256 = $hashCache[$f.FullName] } }
    }
    if ($script:SelfHash) {
        Add-Line "Other copies named LarpScanMax with the same hash: $lsmSame"
        Add-Line "Named LarpScanMax but a DIFFERENT hash          : $($lsmOdd.Count)"
        if ($lsmOdd.Count) {
            Add-Table $lsmOdd 300
            Add-Result 'WARN' 'LarpScanMax copies' "$($lsmOdd.Count) file(s)/program(s) named LarpScanMax do not match the app you ran (an old version, or something posing as it; listed in report)"
        } else { Add-Result 'PASS' 'LarpScanMax copies' 'Every file and program named LarpScanMax matches the app you ran' }
    } elseif ($lsmOdd.Count) {
        Add-Line 'Files/programs named LarpScanMax (not compared: this scan was not started from LarpScanMax.exe):'
        Add-Table $lsmOdd 300
    }
    $starts = @(Get-CimInstance Win32_StartupCommand | Where-Object { $_.Command -match $bad } | Select-Object Name, Command)
    $tasks = @(Get-ScheduledTask | Where-Object { $_.State -ne 'Disabled' } | ForEach-Object {
        foreach ($a in $_.Actions) { if ($a.Execute -and $a.Execute -match $bad) { [pscustomobject]@{ Task = $_.TaskName; Runs = $a.Execute } } }
    })
    Add-Line "Running from suspicious folders : $($procs.Count)";  if ($procs.Count)  { Add-Table $procs }
    Add-Line "Startup items from those folders: $($starts.Count)"; if ($starts.Count) { Add-Table $starts }
    Add-Line "Scheduled tasks from those paths: $($tasks.Count)";  if ($tasks.Count)  { Add-Table $tasks }
    $hostsAll = @(Get-Content "$env:SystemRoot\System32\drivers\etc\hosts" | Where-Object { $_ -and $_ -notmatch '^\s*#' })
    # Tailscale writes the names of your own devices into the hosts file; that is normal
    $hostsTs  = @($hostsAll | Where-Object { $_ -match '^\s*100\.\d+\.\d+\.\d+\s+\S+\.ts\.net\.?(\s|$)' })
    $hosts    = @($hostsAll | Where-Object { $hostsTs -notcontains $_ })
    Add-Line "Active entries in hosts file     : $($hosts.Count)"; if ($hosts.Count) { $hosts | ForEach-Object { Add-Line "  $_" } }
    if ($hostsTs.Count) { Add-Line "Tailscale entries in hosts file     : $($hostsTs.Count)  (normal, not counted)" }
    $ind = $procs.Count + $starts.Count + $tasks.Count + $hosts.Count
    if ($ind -gt 0) { Add-Result 'WARN' 'Suspicious indicators' "$ind item(s) to review (may be harmless, e.g. installers)" }
    else            { Add-Result 'PASS' 'Suspicious indicators' 'None found' }
} catch { Add-Line '(indicator check could not complete)' }

switch -Wildcard ($script:MalwareVerdict) {
    'CLEAN*'    { Add-Result 'PASS' 'MALWARE SCAN' $script:MalwareVerdict }
    'NOT CLEAN*' { Add-Result 'FAIL' 'MALWARE SCAN' $script:MalwareVerdict }
    'THREATS*'  { Add-Result 'FAIL' 'MALWARE SCAN' $script:MalwareVerdict }
    default     { Add-Result 'WARN' 'MALWARE SCAN' $script:MalwareVerdict }
}

# ---------------------------------------------------------------- DEFENDER
Step 'Microsoft Defender'
Add-Section 'MICROSOFT DEFENDER'
try {
    $mp = Get-MpComputerStatus
    $pref = Get-MpPreference
    if (-not $mp) {
        Add-Line 'Defender not available (a third-party antivirus may be managing protection).'
    } else {
        $yn = { param($v) if ($v) { 'On' } else { 'OFF' } }
        Add-Line "Service enabled (AMServiceEnabled)   : $($mp.AMServiceEnabled)"
        Add-Line "Antivirus enabled                    : $($mp.AntivirusEnabled)"
        Add-Line "Antispyware enabled                  : $($mp.AntispywareEnabled)"
        Add-Line "Real-time protection                 : $(& $yn $mp.RealTimeProtectionEnabled)"
        Add-Line "Behavior monitoring                  : $(& $yn $mp.BehaviorMonitorEnabled)"
        Add-Line "On-access (file) protection          : $(& $yn $mp.OnAccessProtectionEnabled)"
        Add-Line "Downloaded file/attachment scanning  : $(& $yn $mp.IoavProtectionEnabled)"
        Add-Line "Network inspection (NIS)             : $(& $yn $mp.NISEnabled)"
        Add-Line "Tamper protection                    : $(& $yn $mp.IsTamperProtected)"
        Add-Line "Running mode                         : $($mp.AMRunningMode)"
        Add-Line ''
        Add-Line "Antivirus signature version : $($mp.AntivirusSignatureVersion)  (age $($mp.AntivirusSignatureAge) days, updated $($mp.AntivirusSignatureLastUpdated))"
        Add-Line "Antispyware signature age   : $($mp.AntispywareSignatureAge) days"
        Add-Line "Engine version              : $($mp.AMEngineVersion)"
        Add-Line "Platform version            : $($mp.AMProductVersion)"
        Add-Line "Last quick scan             : $($mp.QuickScanEndTime)  (age $($mp.QuickScanAge) days)"
        # Defender reports "never" as age 4294967295 (UInt32 max) with an empty date
        if ($null -eq $mp.FullScanAge -or [uint32]$mp.FullScanAge -ge 100000) { Add-Line 'Last full scan              : never' }
        else { Add-Line "Last full scan              : $($mp.FullScanEndTime)  (age $($mp.FullScanAge) days)" }

        if (-not $mp.AMServiceEnabled -or -not $mp.AntivirusEnabled) { Add-Result 'FAIL' 'Defender enabled' 'Defender is turned off' }
        else { Add-Result 'PASS' 'Defender enabled' "Running ($($mp.AMRunningMode))" }

        if ($mp.RealTimeProtectionEnabled) { Add-Result 'PASS' 'Defender real-time protection' 'On' }
        else { Add-Result 'FAIL' 'Defender real-time protection' 'OFF' }

        if ($mp.BehaviorMonitorEnabled) { Add-Result 'PASS' 'Defender behavior monitoring' 'On' }
        else { Add-Result 'WARN' 'Defender behavior monitoring' 'OFF' }

        if ($mp.IsTamperProtected) { Add-Result 'PASS' 'Defender tamper protection' 'On' }
        else { Add-Result 'WARN' 'Defender tamper protection' 'OFF' }

        $sa = $mp.AntivirusSignatureAge
        if     ($sa -gt 7) { Add-Result 'FAIL' 'Defender definitions' "$sa days old" }
        elseif ($sa -gt 3) { Add-Result 'WARN' 'Defender definitions' "$sa days old" }
        else               { Add-Result 'PASS' 'Defender definitions' "$sa days old" }

        # Use whichever scan is newer, quick or full
        $qa = $mp.QuickScanAge; $scanKind = 'quick'
        if ($null -ne $mp.FullScanAge -and [uint32]$mp.FullScanAge -lt [uint32]$qa) { $qa = $mp.FullScanAge; $scanKind = 'full' }
        if     ($qa -gt 14) { Add-Result 'FAIL' 'Defender last scan' "Last $scanKind scan $qa days ago" }
        elseif ($qa -gt 7)  { Add-Result 'WARN' 'Defender last scan' "Last $scanKind scan $qa days ago" }
        else                { Add-Result 'PASS' 'Defender last scan' "Last $scanKind scan $qa days ago" }
    }

    if ($pref) {
        Add-Line ''
        Add-Line 'Protection settings:'
        Add-Line "Cloud protection (MAPS) level : $($pref.MAPSReporting)   (0=off, 1=basic, 2=advanced)"
        Add-Line "Cloud-delivered block level   : $($pref.CloudBlockLevel)"
        Add-Line "Sample submission             : $($pref.SubmitSamplesConsent)"
        Add-Line "Potentially unwanted apps     : $($pref.PUAProtection)   (0=off, 1=block, 2=audit)"
        Add-Line "Controlled folder access      : $($pref.EnableControlledFolderAccess)   (0=off, 1=on, 2=audit)"
        Add-Line "Network protection            : $($pref.EnableNetworkProtection)   (0=off, 1=on, 2=audit)"
        Add-Line "Scan removable drives         : $(-not $pref.DisableRemovableDriveScanning)"
        Add-Line "Scan archives                 : $(-not $pref.DisableArchiveScanning)"

        if ($pref.MAPSReporting -eq 0) { Add-Result 'WARN' 'Defender cloud protection' 'Off' }
        else { Add-Result 'PASS' 'Defender cloud protection' 'On' }
        if ($pref.PUAProtection -eq 0) { Add-Result 'WARN' 'Defender PUA protection' 'Off (unwanted apps not blocked)' }
        else { Add-Result 'PASS' 'Defender PUA protection' 'On' }

        # Exclusions: malware often adds these to hide, so list them for review
        # Without admin rights Windows returns "N/A: Must be an administrator to view exclusions" instead of the list
        $exP = @($pref.ExclusionPath | Where-Object { $_ -and $_ -notlike 'N/A:*' })
        $exE = @($pref.ExclusionExtension | Where-Object { $_ -and $_ -notlike 'N/A:*' })
        $exR = @($pref.ExclusionProcess | Where-Object { $_ -and $_ -notlike 'N/A:*' })
        $exHidden = [bool](@($pref.ExclusionPath) + @($pref.ExclusionExtension) + @($pref.ExclusionProcess) | Where-Object { $_ -like 'N/A:*' })
        $exCount = ($exP + $exE + $exR).Count
        Add-Line ''
        Add-Line "Exclusions ($exCount total):"
        if ($exP.Count -and $exP[0]) { Add-Line ("  Paths      : " + ($exP -join '; ')) }
        if ($exE.Count -and $exE[0]) { Add-Line ("  Extensions : " + ($exE -join '; ')) }
        if ($exR.Count -and $exR[0]) { Add-Line ("  Processes  : " + ($exR -join '; ')) }
        if ($exHidden) { Add-Line '  (Windows only shows exclusions to an administrator)' }
        if ($exCount -gt 0) { Add-Result 'WARN' 'Defender exclusions' "$exCount exclusion(s) set, review in report" }
        elseif ($exHidden) { Add-Result 'WARN' 'Defender exclusions' 'Could not be read without administrator rights' }
        else { Add-Result 'PASS' 'Defender exclusions' 'None' }
    }

    # Threat history
    Add-Line ''
    Add-Line 'Threat detections (Defender history):'
    $det = Get-MpThreatDetection
    $cut = (Get-Date).AddDays(-30)
    $recent = @($det | Where-Object { $_.InitialDetectionTime -gt $cut })
    if ($det) {
        $names = @{}
        foreach ($t in (Get-MpThreat)) { $names[$t.ThreatID] = $t.ThreatName }
        Add-Table ($det | Sort-Object InitialDetectionTime -Descending | Select-Object -First 15 InitialDetectionTime,
            @{n='Threat';e={ $names[$_.ThreatID] }}, ActionSuccess, @{n='Resource';e={ ($_.Resources -join '; ') }})
    } else { Add-Line '(none recorded)' }
    $active    = @($det | Where-Object { -not $_.ActionSuccess -and -not (Test-ContainedDetection $_.Resources) }).Count
    $recentSys = @($recent | Where-Object { -not (Test-ContainedDetection $_.Resources) })
    $recentArc = $recent.Count - $recentSys.Count
    if ($active -gt 0)            { Add-Result 'FAIL' 'Defender threats' "$active detection(s) where cleanup did NOT succeed" }
    elseif ($recentSys.Count)     { Add-Result 'WARN' 'Defender threats' ("$($recentSys.Count) threat(s) detected in last 30 days (cleaned)" + $(if ($recentArc) { ", plus $recentArc inside archive/disk-image files" })) }
    elseif ($recentArc -gt 0)     { Add-Result 'WARN' 'Defender threats' "$recentArc detection(s) in last 30 days, all inside archive/disk-image files (see MALWARE SCAN section)" }
    else                          { Add-Result 'PASS' 'Defender threats' 'No detections in last 30 days' }

    # Defender operational log: detections, protection disabled, settings changed
    Add-Line ''
    Add-Line 'Defender event log, last 30 days (1116/1117 detected/acted, 5001 real-time disabled, 5007 settings changed):'
    $dEv = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Windows Defender/Operational'; Id = 1116,1117,1118,1119,5001,5007,3002; StartTime = (Get-Date).AddDays(-30) } -ErrorAction SilentlyContinue
    if ($dEv) {
        Add-Table ($dEv | Select-Object -First 15 TimeCreated, Id, @{n='Message';e={ ($_.Message -split "`r?`n")[0] }})
    } else { Add-Line '(none)' }
    $off = @($dEv | Where-Object { $_.Id -eq 5001 }).Count
    if ($off -gt 0) { Add-Result 'WARN' 'Defender was disabled' "Real-time protection turned off $off time(s) in 30 days" }
} catch { Add-Result 'WARN' 'Defender' 'Could not read all Defender details' }

# ---------------------------------------------------------------- EVENT LOG
Step 'Event logs (last 7 days)'
Add-Section 'EVENT LOG: CRITICAL/ERROR EVENTS, LAST 7 DAYS'
try {
    $since = (Get-Date).AddDays(-7)
    $evts  = Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2; StartTime = $since } -ErrorAction SilentlyContinue
    $total = @($evts).Count
    Add-Line "Total System errors/criticals: $total"
    Add-Line ''
    Add-Line 'Most frequent sources:'
    Add-Table ($evts | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First 10 Count, Name)

    $kp  = @($evts | Where-Object { $_.Id -eq 41 -and $_.ProviderName -like '*Kernel-Power*' }).Count
    $bc  = @($evts | Where-Object { $_.Id -eq 1001 -and $_.ProviderName -like '*BugCheck*' }).Count
    $dsk = @($evts | Where-Object { $_.ProviderName -in 'disk','Ntfs','volmgr' -and $_.Id -in 7,11,51,55,98,153 }).Count
    Add-Line ''
    Add-Line "Unexpected shutdowns (Kernel-Power 41): $kp"
    Add-Line "Blue screens (BugCheck 1001)          : $bc"
    Add-Line "Disk/filesystem errors                : $dsk"

    if ($bc -gt 0)  { Add-Result 'FAIL' 'Blue screens' "$bc in the last 7 days" }  else { Add-Result 'PASS' 'Blue screens' 'None in 7 days' }
    if ($kp -gt 0)  { Add-Result 'WARN' 'Unexpected shutdowns' "$kp in the last 7 days" } else { Add-Result 'PASS' 'Unexpected shutdowns' 'None in 7 days' }
    if ($dsk -gt 0) { Add-Result 'FAIL' 'Disk/filesystem errors' "$dsk in the last 7 days" } else { Add-Result 'PASS' 'Disk/filesystem errors' 'None in 7 days' }

    Add-Line ''
    Add-Line 'Latest 15 System errors:'
    Add-Table ($evts | Select-Object -First 15 TimeCreated, Id, ProviderName, @{n='Message';e={ ($_.Message -split "`r?`n")[0] }})

    $appEvts = Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Level = 1, 2; StartTime = $since } -ErrorAction SilentlyContinue
    Add-Line ''
    Add-Line "Application errors/criticals (7 days): $(@($appEvts).Count)"
    Add-Line 'Top crashing apps/sources:'
    Add-Table ($appEvts | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First 8 Count, Name)
} catch { Add-Result 'WARN' 'Event log' 'Could not read event logs' }

# ---------------------------------------------------------------- SERVICES
Step 'Services'
Add-Section 'SERVICES'
try {
    $svcAll = @(Get-CimInstance Win32_Service | Where-Object { $_.StartMode -eq 'Auto' -and $_.State -ne 'Running' -and $_.ExitCode -ne 0 })
    # Downloaded Maps Manager often stops with an error and is harmless; list it but do not warn about it
    $svcOk  = @($svcAll | Where-Object { $_.Name -eq 'MapsBroker' })
    $svc    = @($svcAll | Where-Object { $_.Name -ne 'MapsBroker' })
    Add-Line 'Automatic services that are stopped AND exited with an error:'
    Add-Table ($svc | Select-Object Name, DisplayName, State, ExitCode)
    if ($svcOk.Count) { Add-Line 'Known harmless (not counted): Downloaded Maps Manager (MapsBroker)' }
    $n = @($svc).Count
    if ($n -gt 0) { Add-Result 'WARN' 'Failed services' "$n automatic service(s) stopped with errors" }
    else          { Add-Result 'PASS' 'Failed services' 'None' }
} catch { Add-Result 'WARN' 'Services' 'Could not read services' }

# ---------------------------------------------------------------- NETWORK
Step 'Network'
Add-Section 'NETWORK'
try {
    $cfg = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway }
    foreach ($c in $cfg) {
        Add-Line "Adapter : $($c.InterfaceAlias)"
        Add-Line "IPv4    : $($c.IPv4Address.IPAddress)"
        Add-Line "Gateway : $($c.IPv4DefaultGateway.NextHop)"
        Add-Line "DNS     : $(($c.DNSServer.ServerAddresses) -join ', ')"
    }
    $gw = ($cfg | Select-Object -First 1).IPv4DefaultGateway.NextHop
    if ($gw) {
        if (Test-Connection -ComputerName $gw -Count 2 -Quiet) { Add-Result 'PASS' 'Gateway ping' "$gw reachable" }
        else { Add-Result 'FAIL' 'Gateway ping' "$gw not reachable" }
    } else { Add-Result 'FAIL' 'Network' 'No default gateway (not connected?)' }

    $internetHost = '8.8.8.8'   # Google public DNS, used only as a well-known internet ping target
    if (Test-Connection -ComputerName $internetHost -Count 2 -Quiet) { Add-Result 'PASS' 'Internet ping' "$internetHost reachable" }
    else { Add-Result 'FAIL' 'Internet ping' "$internetHost not reachable" }

    $dns = Resolve-DnsName -Name microsoft.com -Type A -ErrorAction SilentlyContinue
    if ($dns) { Add-Result 'PASS' 'DNS lookup' 'microsoft.com resolved' } else { Add-Result 'FAIL' 'DNS lookup' 'Could not resolve microsoft.com' }

    Add-Line ''
    Add-Line 'Wi-Fi / Ethernet adapters:'
    Add-Table (Get-NetAdapter | Where-Object Status -eq 'Up' | Select-Object Name, InterfaceDescription, LinkSpeed)
} catch { Add-Result 'WARN' 'Network' 'Could not complete network checks' }

# ---------------------------------------------------------------- BATTERY
try {
    $bat = Get-CimInstance Win32_Battery
    if ($bat) {
        Add-Section 'BATTERY'
        Add-Line "Charge: $($bat.EstimatedChargeRemaining) %  (status code $($bat.BatteryStatus))"
    }
} catch {}

# ---------------------------------------------------------------- STARTUP / PROCESSES / SOFTWARE
Step 'Startup items, processes, software'
Add-Section 'STARTUP PROGRAMS'
try {
    $st = Get-CimInstance Win32_StartupCommand
    Add-Line "Count: $(@($st).Count)"
    Add-Table ($st | Select-Object Name, Location, Command)
    if (@($st).Count -gt 20) { Add-Result 'WARN' 'Startup programs' "$(@($st).Count) programs start with Windows" }
    else                     { Add-Result 'PASS' 'Startup programs' "$(@($st).Count) programs start with Windows" }
} catch {}

Add-Section 'TOP PROCESSES'
try {
    Add-Line 'By memory:'
    Add-Table (Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 8 Name, Id, @{n='RAM_MB';e={[math]::Round($_.WorkingSet64/1MB,0)}})
    Add-Line ''
    Add-Line 'By CPU time:'
    Add-Table (Get-Process | Where-Object CPU | Sort-Object CPU -Descending | Select-Object -First 8 Name, Id, @{n='CPU_sec';e={[math]::Round($_.CPU,0)}})
} catch {}

Add-Section 'INSTALLED SOFTWARE'
try {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $apps = Get-ItemProperty $keys | Where-Object DisplayName | Sort-Object DisplayName -Unique
    Add-Line "Count: $(@($apps).Count)"
    Add-Table ($apps | Select-Object DisplayName, DisplayVersion, Publisher)
} catch {}

# ================================================================ EXTENDED SECURITY CHECKS
$riskWords   = 'crack|keygen|key\s?gen|patcher|activator|kmspico|kmsauto|\bkms\b|loader|torrent|vuze|emule|limewire|repack|fitgirl|\btrainer\b|cheat\s?engine|hack|bypass'
$remoteTools = 'anydesk|teamviewer|ultraviewer|rustdesk|supremo|ammyy|screenconnect|connectwise|splashtop|logmein|radmin|tightvnc|realvnc|ultravnc|\bvnc\b|dwservice|atera|meshagent|mesh agent|zoho assist|gotoassist|chrome remote'
$userDirs    = @(Get-ChildItem 'C:\Users' -Directory -Force | Where-Object { $_.Name -notin 'Public', 'Default', 'Default User', 'All Users' })

# ---------------------------------------------------------------- PERSISTENCE
Step 'Persistence: startup items, scheduled tasks, services, WMI'
Add-Section 'PERSISTENCE: THINGS THAT START AUTOMATICALLY'
try {
    # Run keys
    Add-Line 'Registry Run keys:'
    $runKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce')
    $skipProps = 'PSPath', 'PSParentPath', 'PSChildName', 'PSDrive', 'PSProvider'
    $runRows = @()
    foreach ($k in $runKeys) {
        $p = Get-ItemProperty -Path $k -ErrorAction SilentlyContinue
        if (-not $p) { continue }
        foreach ($prop in $p.PSObject.Properties) {
            if ($skipProps -contains $prop.Name) { continue }
            $exe = Get-ExePath ([string]$prop.Value)
            $sg  = Get-Sig $exe
            $runRows += [pscustomobject]@{ Location = $k; Name = $prop.Name; Command = [string]$prop.Value; Signature = $sg.Status; Signer = $sg.Signer; UserFolder = (Test-UserPath $exe) }
            $script:Snap.Startup += "RUN|$($prop.Name)|$(Get-StableKey ([string]$prop.Value))"
        }
    }
    Add-Table $runRows
    $runBad = @($runRows | Where-Object { $_.Signature -ne 'Valid' -and $_.UserFolder })
    $runTamper = @($runRows | Where-Object { $_.Signature -eq 'HashMismatch' })
    if ($runTamper.Count)  { Add-Result 'FAIL' 'Startup (Run keys)' "$($runTamper.Count) entry(ies) with a TAMPERED signature" }
    elseif ($runBad.Count) { Add-Result 'WARN' 'Startup (Run keys)' "$($runBad.Count) unsigned program(s) starting from user folders" }
    else                   { Add-Result 'PASS' 'Startup (Run keys)' "$($runRows.Count) entries, none suspicious" }

    # Startup folders
    Add-Line ''
    Add-Line 'Startup folders:'
    $sfPaths = @("$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup") + @($userDirs | ForEach-Object { "$($_.FullName)\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup" })
    $sfFiles = @(Get-ChildItem -Path $sfPaths -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })
    Add-Table ($sfFiles | Select-Object Name, LastWriteTime, FullName)
    foreach ($f in $sfFiles) { $script:Snap.Startup += "FOLDER|$($f.Name)" }
    if ($sfFiles.Count) { Add-Result 'PASS' 'Startup folders' "$($sfFiles.Count) item(s), listed in report" } else { Add-Result 'PASS' 'Startup folders' 'Empty' }

    # Scheduled tasks (non-Microsoft)
    Add-Line ''
    Add-Line 'Scheduled tasks (excluding built-in Microsoft tasks):'
    $susArgs = '-enc|-encodedcommand|-w(indowstyle)?\s+hidden|downloadstring|downloadfile|\biex\b|invoke-expression|frombase64|bitsadmin|certutil.*urlcache|mshta|regsvr32.*http|rundll32.*javascript|powershell.*http'
    $taskRows = @()
    $tasks = @(Get-ScheduledTask | Where-Object { $_.TaskPath -notlike '\Microsoft\*' })
    foreach ($t in $tasks) {
        foreach ($a in $t.Actions) {
            if (-not $a.Execute) { continue }
            $exe = Get-ExePath $a.Execute
            $sg  = Get-Sig $exe
            $sus = [bool](("$($a.Execute) $($a.Arguments)") -match $susArgs)
            $taskRows += [pscustomobject]@{ Task = "$($t.TaskPath)$($t.TaskName)"; State = $t.State; Runs = $a.Execute; Args = $a.Arguments; Signature = $sg.Status; SuspiciousArgs = $sus; UserFolder = (Test-UserPath $exe) }
            $script:Snap.Tasks += "$($t.TaskPath)$($t.TaskName)|$(Get-StableKey ([string]$a.Execute))"
        }
    }
    # Long task names (OneDrive SIDs, Google GUIDs) plus paths overflow 220 columns and squeeze the last column to one letter
    Add-Table ($taskRows | Select-Object Task, State, Runs, Signature, SuspiciousArgs, UserFolder) 400
    $taskSus = @($taskRows | Where-Object { $_.SuspiciousArgs -or ($_.Signature -ne 'Valid' -and $_.UserFolder) })
    if ($taskSus.Count) {
        Add-Line 'Tasks worth a closer look:'
        Add-Table ($taskSus | Select-Object Task, Runs, Args)
        Add-Result 'WARN' 'Scheduled tasks' "$($taskSus.Count) suspicious task(s) (hidden/encoded commands or unsigned from user folders)"
    } else { Add-Result 'PASS' 'Scheduled tasks' "$($taskRows.Count) third-party task(s), none suspicious" }

    # Services outside Windows folder
    Add-Line ''
    Add-Line 'Services running from outside C:\Windows:'
    $svcRows = @()
    $svcs = @(Get-CimInstance Win32_Service | Where-Object { $_.PathName -and $_.PathName -notmatch '^"?C:\\Windows\\' })
    foreach ($s in $svcs) {
        $exe = Get-ExePath $s.PathName
        $sg  = Get-Sig $exe
        $svcRows += [pscustomobject]@{ Name = $s.Name; Display = $s.DisplayName; StartMode = $s.StartMode; State = $s.State; Path = $exe; Signature = $sg.Status; Signer = $sg.Signer; UserFolder = (Test-UserPath $exe) }
        $script:Snap.Services += "$($s.Name)|$(Get-StableKey ([string]$exe))"
    }
    Add-Table ($svcRows | Select-Object Name, StartMode, State, Signature, Signer, Path)
    $svcTamper = @($svcRows | Where-Object { $_.Signature -eq 'HashMismatch' })
    $svcBad    = @($svcRows | Where-Object { $_.Signature -ne 'Valid' -and $_.UserFolder })
    if ($svcTamper.Count)  { Add-Result 'FAIL' 'Third-party services' "$($svcTamper.Count) service(s) with a TAMPERED signature" }
    elseif ($svcBad.Count) { Add-Result 'WARN' 'Third-party services' "$($svcBad.Count) unsigned service(s) running from user folders" }
    else                   { Add-Result 'PASS' 'Third-party services' "$($svcRows.Count) service(s), none suspicious" }

    # WMI event subscriptions (a favorite hiding place)
    Add-Line ''
    Add-Line 'WMI event subscriptions (normally only the built-in SCM entries):'
    $wmiC = @(Get-CimInstance -Namespace root/subscription -ClassName __EventConsumer | Where-Object { $_.Name -ne 'SCM Event Log Consumer' })
    $wmiF = @(Get-CimInstance -Namespace root/subscription -ClassName __EventFilter   | Where-Object { $_.Name -ne 'SCM Event Log Filter' })
    Add-Line "Extra consumers: $($wmiC.Count)   Extra filters: $($wmiF.Count)"
    foreach ($c in $wmiC) { Add-Line "  Consumer: $($c.Name) [$($c.CimClass.CimClassName)] $($c.CommandLineTemplate) $($c.ScriptText)" }
    foreach ($f in $wmiF) { Add-Line "  Filter  : $($f.Name)  $($f.Query)" }
    if ($wmiC.Count -or $wmiF.Count) { Add-Result 'FAIL' 'WMI persistence' "$($wmiC.Count + $wmiF.Count) unexpected WMI subscription(s)" }
    else { Add-Result 'PASS' 'WMI persistence' 'None' }

    # Winlogon / IFEO / AppInit
    Add-Line ''
    Add-Line 'Logon-hijack checks:'
    $wlKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    $shell = Get-Reg $wlKey 'Shell'; $uinit = Get-Reg $wlKey 'Userinit'
    Add-Line "Winlogon Shell   : $shell"
    Add-Line "Winlogon Userinit: $uinit"
    $wlBad = ($shell -and $shell -ne 'explorer.exe') -or ($uinit -and $uinit -notmatch '^C:\\Windows\\system32\\userinit\.exe,?$')
    $ifeo = @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options' -ErrorAction SilentlyContinue |
              Where-Object { (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).Debugger } |
              ForEach-Object { "$($_.PSChildName) -> $((Get-ItemProperty $_.PSPath).Debugger)" })
    $appInit = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows' 'AppInit_DLLs'
    Add-Line "IFEO debugger hijacks: $($ifeo.Count)"; foreach ($i in $ifeo) { Add-Line "  $i" }
    Add-Line "AppInit_DLLs      : $appInit"
    if ($wlBad -or $ifeo.Count -or $appInit) { Add-Result 'FAIL' 'Logon/launch hijack' 'Winlogon, IFEO or AppInit_DLLs has unexpected values' }
    else { Add-Result 'PASS' 'Logon/launch hijack' 'Winlogon, IFEO, AppInit_DLLs normal' }
} catch { Add-Result 'WARN' 'Persistence' "Could not complete all persistence checks" }

# ---------------------------------------------------------------- RUNNING PROGRAM SIGNATURES
Step 'Checking signatures of running programs'
Add-Section 'RUNNING PROGRAMS OUTSIDE C:\Windows (SIGNATURE CHECK)'
try {
    $paths = @(Get-Process | Where-Object { $_.Path -and $_.Path -notmatch '^C:\\Windows\\' } | Select-Object -ExpandProperty Path -Unique)
    $rows = foreach ($p in $paths) {
        $sg = Get-Sig $p
        [pscustomobject]@{ Program = [IO.Path]::GetFileName($p); Signature = $sg.Status; Signer = $sg.Signer; UserFolder = (Test-UserPath $p); Path = $p }
    }
    $rows = @($rows)
    Add-Line "Distinct programs checked: $($rows.Count)"
    # This app is not code-signed yet, so leave out the program that started this scan
    $selfPath = $script:SelfPath
    $notValid = @($rows | Where-Object { $_.Signature -ne 'Valid' -and (-not $selfPath -or $_.Path -ne $selfPath) })
    if ($selfPath -and ($rows | Where-Object { $_.Path -eq $selfPath -and $_.Signature -ne 'Valid' })) { Add-Line "(Skipped, this app: $selfPath)" }
    if ($script:SigError) { Add-Line "Signature check error (first seen): $($script:SigError)" }
    Add-Line 'Not validly signed:'
    Add-Table ($notValid | Sort-Object UserFolder -Descending | Select-Object Program, Signature, UserFolder, Path)
    $tamper = @($rows | Where-Object { $_.Signature -eq 'HashMismatch' })
    $badUser = @($notValid | Where-Object { $_.UserFolder })
    if ($tamper.Count)      { Add-Result 'FAIL' 'Running program signatures' "$($tamper.Count) running program(s) with a TAMPERED signature" }
    elseif ($badUser.Count) { Add-Result 'WARN' 'Running program signatures' "$($badUser.Count) unsigned program(s) running from user folders" }
    else                    { Add-Result 'PASS' 'Running program signatures' "$($notValid.Count) unsigned of $($rows.Count), none in user folders" }
} catch { Add-Result 'WARN' 'Running program signatures' 'Could not complete' }

# ---------------------------------------------------------------- SOFTWARE RISK
Step 'Risky and remote-access software'
Add-Section 'SOFTWARE RISK: RECENT INSTALLS, CRACK TOOLS, REMOTE-ACCESS TOOLS'
try {
    $cut30 = (Get-Date).AddDays(-30)
    $appRows = @($apps | ForEach-Object {
        $d = $null
        if ($_.InstallDate -match '^\d{8}$') { $d = [datetime]::ParseExact($_.InstallDate, 'yyyyMMdd', $null) }
        [pscustomobject]@{ Name = $_.DisplayName; Version = $_.DisplayVersion; Publisher = $_.Publisher; Installed = $d }
    })
    foreach ($a in $appRows) { $script:Snap.Apps += [string]$a.Name }
    Add-Line 'Installed in the last 30 days:'
    $recent = @($appRows | Where-Object { $_.Installed -and $_.Installed -gt $cut30 } | Sort-Object Installed -Descending)
    Add-Table ($recent | Select-Object Name, Version, Publisher, Installed)
    Add-Line ''
    $riskApps = @($appRows | Where-Object { $_.Name -match $riskWords })
    Add-Line 'Installed apps with crack/torrent/activator-style names:'
    Add-Table ($riskApps | Select-Object Name, Version, Publisher)
    if ($riskApps.Count) { Add-Result 'WARN' 'Risky installed apps' "$($riskApps.Count) app(s) match crack/keygen/torrent/activator keywords" }
    else { Add-Result 'PASS' 'Risky installed apps' 'None matched' }

    $remApps = @($appRows | Where-Object { $_.Name -match $remoteTools })
    $remProcs = @(Get-Process | Where-Object { $_.Name -match $remoteTools -or ($_.Path -and $_.Path -match $remoteTools) } | Select-Object Name, Id, Path)
    $remSvcs  = @(Get-Service | Where-Object { $_.Name -match $remoteTools -or $_.DisplayName -match $remoteTools } | Select-Object Name, DisplayName, Status)
    Add-Line ''
    Add-Line 'Remote-access tools installed / running / registered as services:'
    Add-Table ($remApps | Select-Object Name, Version, Publisher)
    if ($remProcs.Count) { Add-Table $remProcs }
    if ($remSvcs.Count)  { Add-Table $remSvcs }
    if ($remProcs.Count -or $remSvcs.Count) { Add-Result 'WARN' 'Remote-access tools' 'Remote-access software is present or running; confirm the user installed it' }
    elseif ($remApps.Count) { Add-Result 'WARN' 'Remote-access tools' 'Remote-access software is installed' }
    else { Add-Result 'PASS' 'Remote-access tools' 'None found' }

    # Leftover folders from crack tools / remote tools
    $scanRoots = @('C:\Program Files', 'C:\Program Files (x86)', 'C:\ProgramData') + @($userDirs | ForEach-Object { "$($_.FullName)\AppData\Roaming"; "$($_.FullName)\AppData\Local" })
    $oddDirs = @(Get-ChildItem -Path $scanRoots -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $riskWords -or $_.Name -match $remoteTools } | Select-Object Name, FullName, LastWriteTime)
    Add-Line ''
    Add-Line 'Folders with suspicious names (leftovers of cracked/remote tools):'
    Add-Table $oddDirs
    if ($oddDirs.Count) { Add-Result 'WARN' 'Suspicious folder names' "$($oddDirs.Count) folder(s) match risky keywords" }
    else { Add-Result 'PASS' 'Suspicious folder names' 'None' }
} catch { Add-Result 'WARN' 'Software risk' 'Could not complete' }

# ---------------------------------------------------------------- BROWSER EXTENSIONS
Step 'Browser extensions'
Add-Section 'BROWSER EXTENSIONS (names and permissions only; no history or passwords)'
try {
    $extRows = @()
    $chromium = @{ 'Chrome' = 'Google\Chrome\User Data'; 'Edge' = 'Microsoft\Edge\User Data'; 'Brave' = 'BraveSoftware\Brave-Browser\User Data'; 'Vivaldi' = 'Vivaldi\User Data'; 'Opera' = 'Opera Software\Opera Stable' }
    $broadHost = 'all_urls|^\*://\*/\*$|^https?://\*/\*$'
    foreach ($u in $userDirs) {
        foreach ($b in $chromium.Keys) {
            $base = Join-Path $u.FullName "AppData\Local\$($chromium[$b])"
            if ($b -eq 'Opera') { $base = Join-Path $u.FullName 'AppData\Roaming\Opera Software\Opera Stable' }
            if (-not (Test-Path $base)) { continue }
            $profiles = @(Get-ChildItem $base -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(Default|Profile \d+)$' })
            if ($b -eq 'Opera') { $profiles = @(Get-Item $base) }
            foreach ($pr in $profiles) {
                $extRoot = Join-Path $pr.FullName 'Extensions'
                if (-not (Test-Path $extRoot)) { continue }
                foreach ($e in (Get-ChildItem $extRoot -Directory -ErrorAction SilentlyContinue)) {
                    $verDir = Get-ChildItem $e.FullName -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
                    if (-not $verDir) { continue }
                    $mf = Join-Path $verDir.FullName 'manifest.json'
                    if (-not (Test-Path $mf)) { continue }
                    try { $m = Get-Content $mf -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch { continue }
                    $name = [string]$m.name
                    if ($name -like '__MSG_*') {
                        $key = $name.Substring(6).TrimEnd('_')
                        foreach ($loc in @($m.default_locale, 'en', 'en_US')) {
                            if (-not $loc) { continue }
                            $mp = Join-Path $verDir.FullName "_locales\$loc\messages.json"
                            if (Test-Path $mp) {
                                try { $msgs = Get-Content $mp -Raw -Encoding UTF8 | ConvertFrom-Json; if ($msgs.$key.message) { $name = [string]$msgs.$key.message; break } } catch {}
                            }
                        }
                    }
                    $perms = @(@($m.permissions) + @($m.host_permissions) + @($m.optional_permissions) | Where-Object { $_ -is [string] })
                    $flags = @()
                    if ($perms | Where-Object { $_ -match $broadHost })  { $flags += 'reads all sites' }
                    if ($perms -contains 'cookies')                      { $flags += 'cookies' }
                    if ($perms -contains 'webRequestBlocking' -or $perms -contains 'webRequest') { $flags += 'intercepts web traffic' }
                    if ($perms -contains 'nativeMessaging')              { $flags += 'talks to local program' }
                    if ($perms -contains 'history')                      { $flags += 'history' }
                    if ($perms -contains 'clipboardRead')                { $flags += 'clipboard' }
                    if ($perms -contains 'proxy')                        { $flags += 'proxy' }
                    if ($perms -contains 'debugger')                     { $flags += 'debugger' }
                    $extRows += [pscustomobject]@{ User = $u.Name; Browser = $b; Name = $name; Id = $e.Name; Version = [string]$m.version; Risk = ($flags -join ', ') }
                    $script:Snap.Extensions += "$b|$($e.Name)"
                }
            }
        }
        # Firefox
        foreach ($fx in (Get-ChildItem (Join-Path $u.FullName 'AppData\Roaming\Mozilla\Firefox\Profiles\*\extensions.json') -ErrorAction SilentlyContinue)) {
            try {
                $j = Get-Content $fx.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
                foreach ($ad in @($j.addons | Where-Object { $_.type -eq 'extension' -and $_.location -eq 'app-profile' -and $_.active -and -not $_.isBuiltin -and -not $_.isSystem -and [string]$_.id -notmatch '@mozilla\.(org|com)$' })) {
                    $extRows += [pscustomobject]@{ User = $u.Name; Browser = 'Firefox'; Name = [string]$ad.defaultLocale.name; Id = [string]$ad.id; Version = [string]$ad.version; Risk = (@($ad.userPermissions.permissions) -join ', ') }
                    $script:Snap.Extensions += "Firefox|$($ad.id)"
                }
            } catch {}
        }
    }
    Add-Line "Extensions found: $($extRows.Count)"
    Add-Table ($extRows | Sort-Object Risk -Descending | Select-Object User, Browser, Name, Version, Risk, Id)
    $riskyExt = @($extRows | Where-Object { $_.Risk -match 'intercepts|talks to local|proxy|debugger|clipboard' -or ($_.Risk -match 'reads all sites' -and $_.Risk -match 'cookies') })
    if ($riskyExt.Count) {
        Add-Line 'Extensions with high-risk permission combinations:'
        Add-Table ($riskyExt | Select-Object Browser, Name, Risk, Id)
        Add-Result 'WARN' 'Browser extensions' "$($riskyExt.Count) extension(s) with high-risk permissions (see report)"
    } else { Add-Result 'PASS' 'Browser extensions' "$($extRows.Count) extension(s), none with high-risk combinations" }

    # Forced settings via browser policy (a common hijack method)
    $polKeys = 'HKLM:\SOFTWARE\Policies\Google\Chrome', 'HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave', 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox'
    $polFound = @()
    foreach ($pk in $polKeys) {
        if (Test-Path $pk) {
            $pp = Get-ItemProperty $pk
            foreach ($prop in $pp.PSObject.Properties) { if ($skipProps -notcontains $prop.Name) { $polFound += "$pk : $($prop.Name) = $($prop.Value)" } }
            foreach ($sub in (Get-ChildItem $pk -ErrorAction SilentlyContinue)) { $polFound += "$($sub.Name) (sub-key with $($sub.ValueCount) value(s))" }
        }
    }
    Add-Line ''
    Add-Line 'Browser policy overrides (forced extensions / homepage / search engine):'
    if ($polFound.Count) { $polFound | ForEach-Object { Add-Line "  $_" }; Add-Result 'WARN' 'Browser policies' "$($polFound.Count) policy setting(s) forced on browsers (hijack or company policy)" }
    else { Add-Line '(none)'; Add-Result 'PASS' 'Browser policies' 'None' }
} catch { Add-Result 'WARN' 'Browser extensions' 'Could not complete' }

# ---------------------------------------------------------------- SECURITY SETTINGS
Step 'Security settings'
Add-Section 'SECURITY SETTINGS THAT MALWARE OR CRACKS OFTEN TURN OFF'
try {
    $polSys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    $lua = Get-Reg $polSys 'EnableLUA'; $cpb = Get-Reg $polSys 'ConsentPromptBehaviorAdmin'
    Add-Line "UAC enabled (EnableLUA)        : $lua"
    Add-Line "UAC admin prompt behavior      : $cpb   (0 = silent elevation, 5 = default)"
    if ($lua -eq 0 -or $cpb -eq 0) { Add-Result 'FAIL' 'UAC' 'User Account Control is off or set to silent' } else { Add-Result 'PASS' 'UAC' 'On' }

    $ss  = Get-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' 'SmartScreenEnabled'
    $ssp = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableSmartScreen'
    Add-Line "SmartScreen (Explorer)         : $ss"
    Add-Line "SmartScreen policy             : $ssp"
    if ($ss -eq 'Off' -or $ssp -eq 0) { Add-Result 'WARN' 'SmartScreen' 'Turned off' } else { Add-Result 'PASS' 'SmartScreen' 'On' }

    $sb = $null; try { $sb = Confirm-SecureBootUEFI } catch {}
    Add-Line "Secure Boot                    : $sb"
    if ($sb -eq $false) { Add-Result 'WARN' 'Secure Boot' 'Off' } elseif ($sb -eq $true) { Add-Result 'PASS' 'Secure Boot' 'On' }

    $tpm = Get-Tpm
    if ($tpm) { Add-Line "TPM present / ready            : $($tpm.TpmPresent) / $($tpm.TpmReady)" }

    $hvci = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled'
    Add-Line "Memory integrity (core isolation): $hvci"

    $wu = (Get-CimInstance Win32_Service -Filter "Name='wuauserv'").StartMode
    $nau = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoUpdate'
    Add-Line "Windows Update service         : $wu   NoAutoUpdate policy: $nau"
    if ($wu -eq 'Disabled' -or $nau -eq 1) { Add-Result 'WARN' 'Windows Update' 'Updates are disabled' } else { Add-Result 'PASS' 'Windows Update' 'Enabled' }

    $dp1 = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender' 'DisableAntiSpyware'
    $dp2 = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender' 'DisableAntiVirus'
    $dp3 = Get-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection' 'DisableRealtimeMonitoring'
    Add-Line "Defender disabled by policy    : AntiSpyware=$dp1 AntiVirus=$dp2 RealTime=$dp3"
    if ($dp1 -eq 1 -or $dp2 -eq 1 -or $dp3 -eq 1) { Add-Result 'FAIL' 'Defender policy' 'Defender is disabled through policy/registry (often done by malware or cracks)' }
    else { Add-Result 'PASS' 'Defender policy' 'No disable policies' }

    $smb1 = (Get-SmbServerConfiguration).EnableSMB1Protocol
    Add-Line "SMBv1 enabled                  : $smb1"
    if ($smb1) { Add-Result 'WARN' 'SMBv1' 'Old, insecure SMBv1 is enabled' }

    Add-Line ''
    Add-Line 'Inbound firewall allow-rules pointing at programs in user folders:'
    $fwBad = @(Get-NetFirewallRule -Enabled True -Direction Inbound -Action Allow | ForEach-Object {
        $af = $_ | Get-NetFirewallApplicationFilter
        if ($af.Program -and $af.Program -ne 'Any' -and (Test-UserPath $af.Program)) { [pscustomobject]@{ Rule = $_.DisplayName; Program = $af.Program } }
    })
    # The same program usually has a TCP and a UDP rule, so show one line per program
    $fwProgs = @($fwBad | Group-Object Program | ForEach-Object { [pscustomobject]@{ Program = $_.Name; Rules = $_.Count; Name = ($_.Group | Select-Object -First 1).Rule } })
    $fwTemp  = @($fwProgs | Where-Object { $_.Program -match '\\Temp\\' })
    Add-Table $fwProgs
    if ($fwProgs.Count) {
        $fwMsg = "$($fwProgs.Count) program(s) in user folders have inbound allow-rules (usually games and chat apps)"
        if ($fwTemp.Count) { $fwMsg += "; $($fwTemp.Count) in a Temp folder, often a leftover from an installer, safe to delete the rule" }
        Add-Result 'WARN' 'Firewall allow-rules' $fwMsg
    } else { Add-Result 'PASS' 'Firewall allow-rules' 'None suspicious' }
} catch { Add-Result 'WARN' 'Security settings' 'Could not complete' }

# ---------------------------------------------------------------- ACCOUNTS & REMOTE ACCESS
Step 'Accounts and remote access'
Add-Section 'ACCOUNTS AND REMOTE ACCESS'
try {
    $lu = @(Get-LocalUser)
    Add-Line 'Local accounts:'
    Add-Table ($lu | Select-Object Name, Enabled, PasswordRequired, LastLogon, PasswordLastSet)
    foreach ($x in $lu) { $script:Snap.Users += "$($x.Name)|Enabled=$($x.Enabled)" }
    $guest = @($lu | Where-Object { $_.Name -eq 'Guest' -and $_.Enabled })
    $nopw  = @($lu | Where-Object { $_.Enabled -and -not $_.PasswordRequired -and $_.Name -notin 'DefaultAccount','WDAGUtilityAccount' })
    if ($guest.Count) { Add-Result 'WARN' 'Guest account' 'Guest account is enabled' }
    if ($nopw.Count)  { Add-Result 'WARN' 'Accounts without password' "$($nopw.Count) enabled account(s) do not require a password: $(($nopw | ForEach-Object Name) -join ', ')" }
    if (-not $guest.Count -and -not $nopw.Count) { Add-Result 'PASS' 'Local accounts' "$($lu.Count) accounts, no guest/blank-password issues" }

    Add-Line ''
    Add-Line 'Members of the local Administrators group:'
    $admGroup = Get-LocalGroup -SID 'S-1-5-32-544'
    $adm = @(Get-LocalGroupMember -Group $admGroup.Name)
    Add-Table ($adm | Select-Object Name, ObjectClass, PrincipalSource)
    foreach ($x in $adm) { $script:Snap.Admins += [string]$x.Name }
    Add-Result 'PASS' 'Administrators' "$($adm.Count) admin member(s): $(($adm | ForEach-Object Name) -join ', ')"

    Add-Line ''
    $rdp  = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections'
    $nla  = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' 'UserAuthentication'
    $ra   = Get-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' 'fAllowToGetHelp'
    Add-Line "Remote Desktop enabled      : $(if ($rdp -eq 0) { 'YES' } else { 'No' })   (NLA required: $nla)"
    Add-Line "Remote Assistance allowed   : $(if ($ra -eq 1) { 'YES' } else { 'No' })"
    if ($rdp -eq 0) { Add-Result 'WARN' 'Remote Desktop' 'Remote Desktop is enabled' } else { Add-Result 'PASS' 'Remote Desktop' 'Disabled' }
    if ($ra -eq 1)  { Add-Result 'WARN' 'Remote Assistance' 'Allowed' }

    $remSvc = Get-Service -Name WinRM, sshd, RemoteRegistry, TlntSvr, TermService, SessionEnv -ErrorAction SilentlyContinue | Select-Object Name, Status, StartType
    Add-Line 'Remote-capable services:'
    Add-Table $remSvc
    $remOn = @($remSvc | Where-Object { $_.Status -eq 'Running' -and $_.Name -in 'WinRM', 'sshd', 'RemoteRegistry', 'TlntSvr' })
    if ($remOn.Count) { Add-Result 'WARN' 'Remote services' "Running: $(($remOn | ForEach-Object Name) -join ', ')" } else { Add-Result 'PASS' 'Remote services' 'WinRM/SSH/RemoteRegistry/Telnet not running' }
} catch { Add-Result 'WARN' 'Accounts' 'Could not complete' }

# ---------------------------------------------------------------- NETWORK RED FLAGS
Step 'Network red flags'
Add-Section 'NETWORK RED FLAGS'
try {
    # DNS servers
    $knownDns = '8.8.8.8', '8.8.4.4', '1.1.1.1', '1.0.0.1', '9.9.9.9', '149.112.112.112', '208.67.222.222', '208.67.220.220', '75.75.75.75', '75.75.76.76'
    # Only adapters that are connected: a disconnected Wi-Fi adapter keeps its old DNS servers and listed them twice
    $upIdx = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up' | ForEach-Object ifIndex)
    $dnsRows = @(Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object { $_.ServerAddresses -and ($upIdx.Count -eq 0 -or $upIdx -contains $_.InterfaceIndex) } | ForEach-Object {
        foreach ($s in $_.ServerAddresses) { [pscustomobject]@{ Adapter = $_.InterfaceAlias; DNS = $s; Known = ((Test-PrivateIP $s) -or ($knownDns -contains $s)) } }
    })
    Add-Line 'DNS servers:'
    Add-Table $dnsRows
    $oddDns = @($dnsRows | Where-Object { -not $_.Known -and $_.Adapter -notmatch 'Loopback|vEthernet' })
    $oddList = @($oddDns | ForEach-Object DNS | Select-Object -Unique)
    if ($oddList.Count) {
        # Most unfamiliar DNS servers are just the ISP's. Same test as the network scan: if a made-up
        # name fails to resolve, nothing is redirecting lookups, so this is a note rather than a warning.
        $nxHijack = $true
        try {
            $bogus = ('larpscanmax-{0}.com' -f ([guid]::NewGuid().ToString('N').Substring(0, 12)))
            $r2 = Resolve-DnsName -Name $bogus -Type A -DnsOnly -ErrorAction Stop
            $nxHijack = [bool]($r2 | Where-Object { $_.Type -eq 'A' })
        } catch { $nxHijack = $false }
        if ($nxHijack) { Add-Result 'WARN' 'DNS servers' "Unfamiliar DNS server(s): $($oddList -join ', ') and made-up website names resolve (possible hijack, or an ISP that redirects typos)" }
        else           { Add-Result 'PASS' 'DNS servers' "$($oddList -join ', ') - not a well-known public DNS, most likely your ISP's; no DNS hijacking seen" }
    } else { Add-Result 'PASS' 'DNS servers' 'Private or well-known public DNS' }

    # Proxy
    $ie = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    $pe = Get-Reg $ie 'ProxyEnable'; $ps = Get-Reg $ie 'ProxyServer'; $pac = Get-Reg $ie 'AutoConfigURL'
    $winhttp = (netsh winhttp show proxy 2>$null | Out-String).Trim()
    Add-Line ''
    Add-Line "User proxy enabled: $pe   server: $ps   auto-config URL: $pac"
    Add-Line "WinHTTP proxy     : $(($winhttp -split "`r?`n" | Select-Object -Last 1).Trim())"
    if ($pe -eq 1 -or $pac -or ($winhttp -notmatch 'Direct access')) { Add-Result 'WARN' 'Proxy settings' 'A proxy or auto-config script is set (malware can use this to spy on traffic)' } else { Add-Result 'PASS' 'Proxy settings' 'None' }

    # Process map
    $pmap = @{}; Get-Process | ForEach-Object { $pmap[[int]$_.Id] = $_ }

    # Outbound connections
    $est = @(Get-NetTCPConnection -State Established | Where-Object { -not (Test-PrivateIP $_.RemoteAddress) })
    $conn = foreach ($c in $est) {
        $pr = $pmap[[int]$c.OwningProcess]
        $path = $null; $pname = 'unknown'; if ($pr) { $pname = $pr.Name; $path = $pr.Path }
        $sg = Get-Sig $path
        [pscustomobject]@{ Process = $pname; Remote = $c.RemoteAddress; Port = $c.RemotePort; Signature = $sg.Status; UserFolder = (Test-UserPath $path); Path = $path }
    }
    $conn = @($conn)
    Add-Line ''
    Add-Line "Active outbound internet connections: $($conn.Count)"
    Add-Table ($conn | Group-Object Process | ForEach-Object {
        $f = $_.Group[0]
        [pscustomobject]@{ Process = $_.Name; Connections = $_.Count; Ports = (($_.Group.Port | Sort-Object -Unique) -join ','); Signature = $f.Signature; UserFolder = $f.UserFolder }
    } | Sort-Object Connections -Descending)
    $badConn = @($conn | Where-Object { $_.Path -and $_.Signature -ne 'Valid' -and $_.UserFolder } | Select-Object -ExpandProperty Process -Unique)
    $badPort = @($conn | Where-Object { $_.Port -in 4444, 1337, 31337, 6667, 6697, 5555, 9001, 8333 } | Select-Object Process, Remote, Port)
    if ($badConn.Count) { Add-Result 'WARN' 'Outbound connections' "Unsigned program(s) in user folders talking to the internet: $($badConn -join ', ')" } else { Add-Result 'PASS' 'Outbound connections' 'No unsigned user-folder programs connected' }
    if ($badPort.Count) { Add-Line 'Connections to ports often used by malware / IRC / mining:'; Add-Table $badPort; Add-Result 'WARN' 'Suspicious ports' "$($badPort.Count) connection(s) on commonly abused ports" }

    # Listening
    $lis = @(Get-NetTCPConnection -State Listen | Where-Object { $_.LocalAddress -in '0.0.0.0', '::' })
    $lisRows = foreach ($c in $lis) {
        $pr = $pmap[[int]$c.OwningProcess]
        $path = $null; $pname = 'unknown'; if ($pr) { $pname = $pr.Name; $path = $pr.Path }
        $sg = Get-Sig $path
        # Windows and signed apps pick a new random high port every boot; do not call that "new"
        $portKey = "$($c.LocalPort)"
        if ($c.LocalPort -ge 49152 -and ($sg.Status -eq 'Valid' -or $pname -in 'services', 'spoolsv', 'lsass', 'wininit', 'svchost', 'System')) { $portKey = 'dynamic' }
        if ($script:Snap.Listening -notcontains "$pname|$portKey") { $script:Snap.Listening += "$pname|$portKey" }
        [pscustomobject]@{ Process = $pname; Port = $c.LocalPort; Signature = $sg.Status; UserFolder = (Test-UserPath $path) }
    }
    $lisRows = @($lisRows | Sort-Object Port -Unique)
    Add-Line ''
    Add-Line 'Programs listening for connections on all network interfaces:'
    Add-Table ($lisRows | Sort-Object Port)
    $lisBad = @($lisRows | Where-Object { $_.Signature -ne 'Valid' -and $_.UserFolder })
    if ($lisBad.Count) { Add-Result 'WARN' 'Listening ports' "$($lisBad.Count) unsigned user-folder program(s) listening for connections" } else { Add-Result 'PASS' 'Listening ports' "$($lisRows.Count) listener(s), none suspicious" }
} catch { Add-Result 'WARN' 'Network red flags' 'Could not complete' }

# ---------------------------------------------------------------- CRYPTO-MINER / RESOURCE HOG SAMPLE
Step 'Sampling CPU/GPU for hidden miners (20 seconds)'
Add-Section 'HIDDEN CRYPTO-MINER / RESOURCE USE SAMPLE (20 SECONDS)'
try {
    $cores = [int](Get-CimInstance Win32_ComputerSystem).NumberOfLogicalProcessors
    if ($cores -lt 1) { $cores = 1 }
    $a = @{}; Get-Process | ForEach-Object { if ($_.CPU) { $a[[int]$_.Id] = [double]$_.CPU } }
    $gpuSamples = $null
    try { $gpuSamples = Get-Counter '\GPU Engine(*)\Utilization Percentage' -SampleInterval 5 -MaxSamples 4 -ErrorAction Stop } catch { Start-Sleep -Seconds 20 }
    $b = Get-Process
    $cpuRows = foreach ($p in $b) {
        if ($a.ContainsKey([int]$p.Id) -and $p.CPU) {
            $pct = [math]::Round((($p.CPU - $a[[int]$p.Id]) / 20) / $cores * 100, 1)
            [pscustomobject]@{ Process = $p.Name; Id = $p.Id; CPU_Pct = $pct; Path = $p.Path }
        }
    }
    $skipNames = 'MsMpEng', 'MpDefenderCoreService', 'NisSrv', 'Idle', 'System', 'MpCmdRun'
    $cpuRows = @($cpuRows | Where-Object { $_.Name -notin $skipNames -and $_.Id -ne $PID -and $_.Process -notin $skipNames } | Sort-Object CPU_Pct -Descending)
    Add-Line 'Top CPU users over the sample (Defender and this script excluded):'
    Add-Table ($cpuRows | Select-Object -First 8 Process, Id, CPU_Pct, Path)
    $hot = @($cpuRows | Where-Object { $_.CPU_Pct -ge 50 -or ($_.CPU_Pct -ge 25 -and (Test-UserPath $_.Path) -and (Get-Sig $_.Path).Status -ne 'Valid') })
    if ($hot.Count) { Add-Result 'WARN' 'Sustained CPU use' "$(($hot | ForEach-Object Process | Select-Object -Unique) -join ', ') using heavy CPU while idle (possible miner or runaway app)" }
    else { Add-Result 'PASS' 'Sustained CPU use' 'No program hogging CPU during the sample' }

    if ($gpuSamples) {
        $gpuByPid = @{}
        foreach ($s in $gpuSamples) { foreach ($cs in $s.CounterSamples) { if ($cs.InstanceName -match 'pid_(\d+)_') { $id = [int]$Matches[1]; if (-not $gpuByPid.ContainsKey($id)) { $gpuByPid[$id] = 0.0 }; $gpuByPid[$id] += $cs.CookedValue / 4 } } }
        $gpuRows = @($gpuByPid.GetEnumerator() | ForEach-Object {
            $pr = Get-Process -Id $_.Key -ErrorAction SilentlyContinue
            [pscustomobject]@{ Process = $(if ($pr) { $pr.Name } else { "pid $($_.Key)" }); GPU_Pct = [math]::Round($_.Value, 1); Path = $(if ($pr) { $pr.Path } else { $null }) }
        } | Sort-Object GPU_Pct -Descending)
        Add-Line ''
        Add-Line 'Top GPU users over the sample:'
        Add-Table ($gpuRows | Select-Object -First 6)
        $gpuHot = @($gpuRows | Where-Object { $_.GPU_Pct -ge 40 })
        if ($gpuHot.Count) { Add-Result 'WARN' 'Sustained GPU use' "$(($gpuHot | ForEach-Object Process) -join ', ') using heavy GPU (a game or video is normal; otherwise possible miner)" }
    }
} catch { Add-Result 'WARN' 'Miner sampling' 'Could not complete' }

# ---------------------------------------------------------------- DOWNLOADS FOLDER
if (-not $SkipDownloads) {
    Step 'Downloads folder review'
    Add-Section 'DOWNLOADS FOLDER (file names, dates and source websites only; contents are never read)'
    try {
        $execExt = '.exe', '.msi', '.dll', '.scr', '.bat', '.cmd', '.ps1', '.vbs', '.js', '.jse', '.wsf', '.hta', '.jar', '.lnk', '.iso', '.img', '.com', '.cpl', '.reg', '.zip', '.rar', '.7z', '.apk'
        # List each user's folders by name first. A wildcard path such as C:\Users\*\Downloads combined
        # with -Recurse makes Windows PowerShell treat 'Downloads' as a file-name filter, which found nothing.
        $userRoots = @(Get-ChildItem -LiteralPath 'C:\Users' -Directory -Force -ErrorAction SilentlyContinue |
                       Where-Object { $_.Name -notin 'Public', 'Default', 'Default User', 'All Users' } | ForEach-Object FullName)
        $dlDirs = New-Object System.Collections.Generic.List[string]
        foreach ($r in $userRoots) { $d = Join-Path $r 'Downloads'; if (Test-Path -LiteralPath $d) { [void]$dlDirs.Add($d) } }
        # The Downloads folder can be moved (for example to another drive); include the current user's real location
        try {
            $kf = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'
            if ($kf) { $kf = [Environment]::ExpandEnvironmentVariables($kf); if ((Test-Path -LiteralPath $kf) -and -not ($dlDirs -contains $kf)) { [void]$dlDirs.Add($kf) } }
        } catch { Write-Verbose 'Downloads known-folder lookup failed' }
        $dlFiles = @(foreach ($d in $dlDirs) { Get-ChildItem -LiteralPath $d -File -Recurse -Depth 2 -Force -ErrorAction SilentlyContinue }) |
                   Where-Object { $execExt -contains $_.Extension.ToLower() } | Sort-Object LastWriteTime -Descending | Select-Object -First 300
        $dlRows = foreach ($f in $dlFiles) {
            $ext = $f.Extension.ToLower()
            $sig = ''
            if ($ext -in '.exe', '.msi', '.dll', '.scr') { $sig = (Get-Sig $f.FullName).Status }
            $src = ''
            $z = Get-Content -LiteralPath $f.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue
            if ($z) {
                $h = $z | Where-Object { $_ -like 'HostUrl=*' } | Select-Object -First 1
                if ($h) { $u2 = $null; if ([uri]::TryCreate($h.Substring(8), [UriKind]::Absolute, [ref]$u2)) { $src = $u2.Host } }
                if (-not $src) { $src = 'internet (source hidden)' }
            }
            $dbl = [bool]($f.Name -match '\.(pdf|docx?|xlsx?|jpe?g|png|gif|txt|mp3|mp4|avi|mkv)\.(exe|scr|bat|cmd|js|vbs|com|hta)$')
            [pscustomobject]@{ File = $f.Name; Type = $ext; MB = [math]::Round($f.Length / 1MB, 1); Modified = $f.LastWriteTime.ToString('yyyy-MM-dd'); Signature = $sig; Source = $src; DoubleExt = $dbl; Folder = $f.DirectoryName }
        }
        $dlRows = @($dlRows)
        Add-Line "Executable/archive/script files found (latest 300): $($dlRows.Count)"
        Add-Table ($dlRows | Select-Object -First 100 File, Type, MB, Modified, Signature, Source)
        Add-Line ''
        Add-Line 'Where those downloads came from (website counts):'
        Add-Table ($dlRows | Where-Object { $_.Source } | Group-Object Source | Sort-Object Count -Descending | Select-Object -First 15 Count, Name)
        $dblFiles = @($dlRows | Where-Object { $_.DoubleExt })
        $unsigned = @($dlRows | Where-Object { $_.Type -in '.exe', '.msi', '.scr' -and $_.Signature -and $_.Signature -ne 'Valid' })
        $scripts  = @($dlRows | Where-Object { $_.Type -in '.bat', '.cmd', '.ps1', '.vbs', '.js', '.jse', '.wsf', '.hta', '.scr', '.reg', '.com', '.cpl' })
        Add-Line ''
        Add-Line "Unsigned programs/installers in Downloads: $($unsigned.Count)"
        Add-Line "Script-type files in Downloads          : $($scripts.Count)"
        Add-Line "Disguised double-extension files        : $($dblFiles.Count)"
        if ($dblFiles.Count) { Add-Table ($dblFiles | Select-Object File, Folder); Add-Result 'FAIL' 'Disguised files' "$($dblFiles.Count) file(s) pretending to be documents/media but are programs" }
        if ($unsigned.Count -ge 5) { Add-Result 'WARN' 'Unsigned downloads' "$($unsigned.Count) unsigned installers/programs in Downloads" }
        elseif (-not $dblFiles.Count) { Add-Result 'PASS' 'Downloads review' "$($dlRows.Count) item(s) reviewed, $($unsigned.Count) unsigned installer(s)" }
    } catch { Add-Result 'WARN' 'Downloads review' 'Could not complete' }

    # Disk images (ISO, IMG, VHD...) are rare on a normal PC. They are not running programs, but one you do not
    # remember downloading is worth a look, and security/pen-testing images contain hacking tools that Defender flags.
    Add-Section 'DISK IMAGE FILES (ISO, IMG, VHD...) IN USER FOLDERS'
    try {
        $imgExt = '.iso', '.img', '.vhd', '.vhdx', '.vmdk', '.ova'
        $imgDirs = New-Object System.Collections.Generic.List[string]
        foreach ($d in $dlDirs) { [void]$imgDirs.Add($d) }
        foreach ($r in $userRoots) { foreach ($sub in 'Desktop', 'Documents') { $d = Join-Path $r $sub; if (Test-Path -LiteralPath $d) { [void]$imgDirs.Add($d) } } }
        $imgFiles = @(foreach ($d in ($imgDirs | Select-Object -Unique)) { Get-ChildItem -LiteralPath $d -File -Recurse -Depth 2 -Force -ErrorAction SilentlyContinue } ) |
                    Where-Object { $imgExt -contains $_.Extension.ToLower() } | Sort-Object FullName -Unique | Sort-Object LastWriteTime -Descending
        $imgFiles = @($imgFiles)
        $penRx = 'kali|parrot|blackarch|pentoo|backbox|commando|remnux|tails'
        $imgRows = foreach ($f in $imgFiles) {
            [pscustomobject]@{ File = $f.Name; GB = [math]::Round($f.Length / 1GB, 2); Modified = $f.LastWriteTime.ToString('yyyy-MM-dd'); Kind = $(if ($f.Name -match $penRx) { 'security/pen-testing' } else { '' }); Folder = $f.DirectoryName }
        }
        $imgRows = @($imgRows)
        Add-Line "Disk image files found: $($imgRows.Count)"
        if ($imgRows.Count) {
            Add-Table ($imgRows | Select-Object -First 50 File, GB, Modified, Kind, Folder)
            Add-Line ''
            Add-Line 'A disk image is a packed copy of a disc or drive, usually an operating system installer.'
            Add-Line 'It does nothing on its own until it is opened, mounted or used to install something.'
            Add-Line 'If you do not remember downloading one, do not open it; delete it. If you use it, keep it,'
            Add-Line 'and check its SHA256 against the official download page.'
            $pen = @($imgRows | Where-Object { $_.Kind })
            if ($pen.Count) {
                Add-Line 'Security/pen-testing images (such as Kali Linux) contain hacking tools by design, so Defender'
                Add-Line 'flags files inside them. That is expected for a real download from the official site.'
            }
            $penNote = $(if ($pen.Count) { ", $($pen.Count) of them security/pen-testing" } else { '' })
            Add-Result 'WARN' 'Disk image files' "$($imgRows.Count) ISO/disk image(s) in user folders$penNote; delete any you do not recognize (see report)"
        } else { Add-Result 'PASS' 'Disk image files' 'None in Downloads, Desktop or Documents' }
    } catch { Add-Result 'WARN' 'Disk image files' 'Could not complete' }
}

# ---------------------------------------------------------------- BACKUP / RECOVERY
Step 'Backup and recovery'
Add-Section 'BACKUP AND RECOVERY (CAN THEY RECOVER FROM RANSOMWARE?)'
try {
    $rpDate = $null
    try {
        $rp = @(Get-ComputerRestorePoint -ErrorAction Stop | Sort-Object SequenceNumber -Descending)
        if ($rp.Count) { $rpDate = [Management.ManagementDateTimeConverter]::ToDateTime($rp[0].CreationTime); Add-Line "Restore points: $($rp.Count), newest: $rpDate" } else { Add-Line 'Restore points: none' }
    } catch { Add-Line 'Restore points: could not be read' }
    $odRunning = [bool](Get-Process -Name OneDrive -ErrorAction SilentlyContinue)
    $desk = [Environment]::GetFolderPath('Desktop')
    $kfm  = [bool]($desk -match 'OneDrive')
    Add-Line "OneDrive running: $odRunning   Desktop backed up through OneDrive: $kfm"
    $fh = (Get-Service fhsvc -ErrorAction SilentlyContinue).Status
    Add-Line "File History service: $fh"
    $vol = (vssadmin list shadowstorage 2>$null | Out-String).Trim()
    if ($vol -and $vol -notmatch 'No items found') { Add-Line 'Shadow copy storage is configured.' }
    $recent = $rpDate -and (((Get-Date) - $rpDate).TotalDays -le 60)
    if ($recent -or $kfm) { Add-Result 'PASS' 'Backup / recovery' 'A recent restore point or OneDrive backup exists' }
    else { Add-Result 'WARN' 'Backup / recovery' 'No recent restore point and no OneDrive folder backup detected (no easy recovery from ransomware)' }
} catch { Add-Result 'WARN' 'Backup / recovery' 'Could not complete' }

# ---------------------------------------------------------------- CHANGES SINCE LAST CHECK
Step 'Comparing with last month'
Add-Section 'CHANGES SINCE THE LAST HEALTH CHECK'
try {
    $baseDir  = Join-Path $env:ProgramData 'LarpScan'
    $basePath = Join-Path $baseDir 'baseline.json'
    New-Item -ItemType Directory -Path $baseDir -Force | Out-Null
    $current = @{}
    foreach ($k in $script:Snap.Keys) { $current[$k] = @($script:Snap[$k] | Where-Object { $_ } | Sort-Object -Unique) }
    $labels = @{ Startup = 'Startup entries'; Tasks = 'Scheduled tasks'; Services = 'Third-party services'; Apps = 'Installed apps'; Users = 'Local accounts'; Admins = 'Administrators'; Extensions = 'Browser extensions'; Listening = 'Listening programs' }
    if (Test-Path $basePath) {
        $prev = Get-Content $basePath -Raw | ConvertFrom-Json
        Add-Line "Compared with the check run on: $($prev.Date)"
        $anyNew = 0
        foreach ($k in ($labels.Keys | Sort-Object)) {
            $old = @($prev.Data.$k | Where-Object { $_ })
            $new = @($current[$k])
            # Baselines saved by older versions kept version-number folders and random high ports.
            # Bring them into today's format so an app update does not make old items look new.
            if ($k -in 'Startup', 'Tasks', 'Services') { $old = @($old | ForEach-Object { Get-StableKey ([string]$_) } | Sort-Object -Unique) }
            if ($k -eq 'Listening') {
                $old = @($old | ForEach-Object {
                    if ($_ -match '^(.+)\|(\d+)$' -and [int]$Matches[2] -ge 49152 -and $new -contains "$($Matches[1])|dynamic") { "$($Matches[1])|dynamic" } else { $_ }
                } | Sort-Object -Unique)
            }
            $added   = @($new | Where-Object { $old -notcontains $_ })
            $removed = @($old | Where-Object { $new -notcontains $_ })
            Add-Line ''
            Add-Line "$($labels[$k]): $($added.Count) new, $($removed.Count) removed"
            foreach ($x in $added)   { Add-Line "  + $x" }
            foreach ($x in $removed) { Add-Line "  - $x" }
            if ($added.Count -and $k -ne 'Apps') { $anyNew += $added.Count; Add-Result 'WARN' "New since last check: $($labels[$k])" "$($added.Count) new item(s), listed in report" }
        }
        if ($anyNew -eq 0) { Add-Result 'PASS' 'Changes since last check' 'No new startup items, tasks, services, accounts, extensions or listeners' }
        Copy-Item $basePath (Join-Path $baseDir 'baseline.prev.json') -Force
    } else {
        Add-Line 'No earlier check found on this PC. This run is saved as the baseline; the next monthly run will show what changed.'
        Add-Line 'Note: a baseline taken on an already-infected PC treats existing items as normal.'
        Add-Result 'PASS' 'Baseline' 'First run: baseline saved for next month''s comparison'
    }
    [pscustomobject]@{ Date = (Get-Date -Format 'yyyy-MM-dd HH:mm'); Data = $current } | ConvertTo-Json -Depth 4 | Out-File $basePath -Encoding UTF8
} catch { Add-Result 'WARN' 'Baseline comparison' 'Could not complete' }

# ---------------------------------------------------------------- OFFLINE SCAN NOTE
if ($OfflineScan) {
    Add-Section 'DEFENDER OFFLINE SCAN'
    Add-Line 'An offline (boot-time) scan was requested. The PC restarts after this report is saved and scans before Windows loads.'
    Add-Line 'Results are not in this report. They appear in Windows Security > Virus & threat protection > Protection history,'
    Add-Line 'and in the Defender threat history section of the next health check.'
}

# ---------------------------------------------------------------- WRITE REPORT
Step 'Writing report'
$order = @{ FAIL = 0; WARN = 1; PASS = 2 }
$sorted = $script:Summary | Sort-Object { $order[$_.Status] }, Name
$fails = @($script:Summary | Where-Object Status -eq 'FAIL').Count
$warns = @($script:Summary | Where-Object Status -eq 'WARN').Count
$passes = @($script:Summary | Where-Object Status -eq 'PASS').Count

$header = New-Object System.Collections.ArrayList
[void]$header.Add('LARPSCANMAX - PC HEALTH REPORT')
[void]$header.Add("Computer : $env:COMPUTERNAME")
[void]$header.Add("Run time : $(Get-Date -Format 'yyyy-MM-dd HH:mm')   (took $([int]((Get-Date) - $startTime).TotalMinutes) min)")
[void]$header.Add("Script    : LarpScanMax PC scan $ScriptVersion   Scan type: $scanLabel   Downloads review: $(if ($SkipDownloads) { 'skipped' } else { 'included' })")
[void]$header.Add('This report contains system health/configuration data only.')
[void]$header.Add('No personal files, browsing history, or passwords are collected.')
[void]$header.Add('')
if (-not $isAdmin) {
    [void]$header.Add('!! NOT RUN AS ADMINISTRATOR - many checks could not run and results are incomplete.')
    [void]$header.Add('!! Run LarpScanMax again and click Yes on the Windows administrator prompt.')
    [void]$header.Add('')
}
[void]$header.Add("MALWARE SCAN: $($script:MalwareVerdict)")
[void]$header.Add("(Based on a Microsoft Defender $scanLabel; no scan can prove a PC is 100% malware-free.)")
[void]$header.Add('')
[void]$header.Add("RESULT: $fails FAIL, $warns WARN, $passes PASS")
[void]$header.Add(('-' * 70))
foreach ($r in $sorted) { [void]$header.Add(('[{0}] {1}: {2}' -f $r.Status, $r.Name, $r.Detail)) }

try {
    @($header) + @($script:Body) | Out-File -FilePath $ReportPath -Encoding UTF8 -Width 200
    Write-Host ''
    Write-Host "  Done! Report saved to your Desktop:" -ForegroundColor Green
    Write-Host "  $ReportPath" -ForegroundColor Yellow
    Write-Host '  Please send that file back. This window will close shortly.' -ForegroundColor Green
} catch {
    Write-Host '  Could not save the report.' -ForegroundColor Red
}
if (Test-Path -LiteralPath $ReportPath) { Set-Done }
if ($OfflineScan) {
    try {
        for ($i = 30; $i -gt 0; $i--) {
            Write-Host ("`r  Restarting for the offline malware scan in {0} s (close this window to cancel)... " -f $i) -NoNewline -ForegroundColor Yellow
            Start-Sleep -Seconds 1
        }
        Start-MpWDOScan
    } catch { Write-Host '  Could not start the offline scan.' -ForegroundColor Red }
}
if (-not $ProgressFile) { Start-Sleep -Seconds 8 }
