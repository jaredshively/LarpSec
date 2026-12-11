<#
.SYNOPSIS
    LarpScanMax - home network scan (the "job" for the network half of the app).

.DESCRIPTION
    Looks only at the network this PC is connected to, and only if it is a private
    (home or office LAN) network. It never tries passwords and never leaves the LAN.

      - Network and Wi-Fi details for this PC
      - Finds every device on the LAN (ping sweep + ARP table + names)
      - Checks each device for open ports and risky services
      - Checks the router: admin page (HTTP/HTTPS), UPnP, DNS settings, DHCP server
      - Compares with the last scan and lists new or missing devices

    Writes LarpScanMax_Network_<PC>_<date>.txt to -OutDir.
    When -ProgressFile is given (the app does this) it writes "<percent>|<status>" lines to it.

.PARAMETER OutDir
    Where the report is saved. Defaults to the Desktop.

.PARAMETER ProgressFile
    Optional. Used by the LarpScanMax app to show progress.
#>
param(
    [string]$OutDir,
    [string]$ProgressFile
)

$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'
$script:Started = Get-Date
$ScriptVersion = '0.2.9.1'

if (-not $OutDir) { $OutDir = [Environment]::GetFolderPath('Desktop') }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

# ---------------------------------------------------------------- progress
function Set-Progress {
    param([double]$Pct, [string]$Text)
    if (-not $ProgressFile) { return }
    if ($Pct -gt 99.9) { $Pct = 99.9 }
    if ($Pct -lt 0) { $Pct = 0 }
    try {
        $line = ('{0}|{1}' -f $Pct.ToString('0.0', [Globalization.CultureInfo]::InvariantCulture), $Text)
        [IO.File]::WriteAllText($ProgressFile, $line)
    } catch { }
}
function Set-Done {
    if (-not $ProgressFile) { return }
    try { [IO.File]::WriteAllText($ProgressFile, '100.0|DONE|') } catch { }
}
# Progress inside a step: step starts at $Start and covers $Span percent
function Step-Progress {
    param([double]$Start, [double]$Span, [double]$Fraction, [string]$Text)
    if ($Fraction -gt 1) { $Fraction = 1 }
    if ($Fraction -lt 0) { $Fraction = 0 }
    Set-Progress ($Start + $Span * $Fraction) $Text
}

# ---------------------------------------------------------------- report helpers
$script:Lines   = New-Object System.Collections.ArrayList
$script:Results = New-Object System.Collections.ArrayList

function Add-Line  { param([string]$Text = '') ; [void]$script:Lines.Add($Text) }
function Add-Section {
    param([string]$Title)
    Add-Line ''
    Add-Line ('=' * 70)
    Add-Line $Title
    Add-Line ('=' * 70)
}
function Add-Result {
    param([string]$Level, [string]$Name, [string]$Detail = '')
    [void]$script:Results.Add([pscustomobject]@{ Level = $Level; Name = $Name; Detail = $Detail })
    $tag = switch ($Level) { 'PASS' { '[ OK ]' } 'WARN' { '[WARN]' } 'FAIL' { '[FAIL]' } default { '[INFO]' } }
    if ($Detail) { Add-Line ('{0} {1}: {2}' -f $tag, $Name, $Detail) } else { Add-Line ('{0} {1}' -f $tag, $Name) }
}

# ---------------------------------------------------------------- IP helpers
function ConvertTo-Long {
    param([string]$Ip)
    $b = [System.Net.IPAddress]::Parse($Ip).GetAddressBytes()
    return ([int64]$b[0] * 16777216) + ([int64]$b[1] * 65536) + ([int64]$b[2] * 256) + [int64]$b[3]
}
function ConvertTo-IpString {
    param([int64]$Value)
    $a = [math]::Floor($Value / 16777216) % 256
    $b = [math]::Floor($Value / 65536) % 256
    $c = [math]::Floor($Value / 256) % 256
    $d = $Value % 256
    return ('{0}.{1}.{2}.{3}' -f [int]$a, [int]$b, [int]$c, [int]$d)
}
function Test-PrivateIP {
    param([string]$Ip)
    try {
        $b = [System.Net.IPAddress]::Parse($Ip).GetAddressBytes()
        if ($b.Length -ne 4) { return $false }
        if ($b[0] -eq 10) { return $true }
        if ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) { return $true }
        if ($b[0] -eq 192 -and $b[1] -eq 168) { return $true }
        return $false
    } catch { return $false }
}
function Test-LocallyAdministeredMac {
    param([string]$Mac)
    if (-not $Mac -or $Mac.Length -lt 2) { return $false }
    $c = $Mac.Substring(1, 1).ToUpper()
    return ($c -eq '2' -or $c -eq '6' -or $c -eq 'A' -or $c -eq 'E')
}

# ---------------------------------------------------------------- names and makers
# A small list of makers we are sure about. Anything else is simply not labelled.
$script:VendorTable = @{
    '00:15:5D' = 'Hyper-V virtual machine'
    '00:50:56' = 'VMware virtual machine'
    '00:0C:29' = 'VMware virtual machine'
    '08:00:27' = 'VirtualBox virtual machine'
    'B8:27:EB' = 'Raspberry Pi'
    'DC:A6:32' = 'Raspberry Pi'
    'E4:5F:01' = 'Raspberry Pi'
    '00:0E:58' = 'Sonos'
    'FC:EC:DA' = 'Ubiquiti'
    '24:A4:3C' = 'Ubiquiti'
    '80:2A:A8' = 'Ubiquiti'
    '78:8A:20' = 'Ubiquiti'
    '3C:5A:B4' = 'Google'
    'F4:F5:D8' = 'Google'
    '00:09:BF' = 'Nintendo'
    '00:17:AB' = 'Nintendo'
    '28:FF:3C' = 'Apple'
    'A0:D0:5B' = 'Samsung'
    'D4:6C:6D' = 'CommScope (ISP router maker)'
}
function Get-VendorName {
    param([string]$Mac)
    if (-not $Mac -or $Mac.Length -lt 8) { return '' }
    $key = $Mac.Substring(0, 8).ToUpper()
    if ($script:VendorTable.ContainsKey($key)) { return [string]$script:VendorTable[$key] }
    return ''
}

# Asks a device for its Windows (NetBIOS) name. Works for Windows PCs, NAS boxes and some printers.
function Get-NetBiosName {
    param([string]$Ip, [int]$TimeoutMs = 800)
    $udp = $null
    try {
        $q = New-Object System.Collections.Generic.List[byte]
        $q.AddRange([byte[]](0x13, 0x37, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00))
        $q.Add(0x20)
        $q.AddRange([System.Text.Encoding]::ASCII.GetBytes('CKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'))
        $q.Add(0x00)
        $q.AddRange([byte[]](0x00, 0x21, 0x00, 0x01))
        $udp = New-Object System.Net.Sockets.UdpClient
        $udp.Client.ReceiveTimeout = $TimeoutMs
        $udp.Connect($Ip, 137)
        $bytes = $q.ToArray()
        [void]$udp.Send($bytes, $bytes.Length)
        $ep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
        $r = $udp.Receive([ref]$ep)
        if ($r.Length -gt 57) {
            $count = [int]$r[56]
            $off = 57
            for ($n = 0; $n -lt $count; $n++) {
                if (($off + 18) -gt $r.Length) { break }
                $nm = [System.Text.Encoding]::ASCII.GetString($r, $off, 15).Trim()
                $type = [int]$r[$off + 15]
                $flags = ([int]$r[$off + 16] * 256) + [int]$r[$off + 17]
                if ($type -eq 0 -and (($flags -band 0x8000) -eq 0) -and $nm) { return $nm }
                $off += 18
            }
        }
    } catch { }
    finally { if ($udp) { try { $udp.Close() } catch { } } }
    return ''
}

# Reads a DNS name (with compression) out of a reply
function Read-DnsLabels {
    param([byte[]]$B, [int]$Pos)
    $name = ''; $jumped = $false; $next = $Pos; $guard = 0
    while ($guard -lt 60) {
        $guard++
        if ($Pos -ge $B.Length) { break }
        $len = [int]$B[$Pos]
        if ($len -eq 0) { if (-not $jumped) { $next = $Pos + 1 }; break }
        if (($len -band 0xC0) -eq 0xC0) {
            if (($Pos + 1) -ge $B.Length) { break }
            if (-not $jumped) { $next = $Pos + 2 }
            $Pos = (($len -band 0x3F) * 256) + [int]$B[$Pos + 1]
            $jumped = $true
            continue
        }
        if (($Pos + 1 + $len) -gt $B.Length) { break }
        $name += [System.Text.Encoding]::ASCII.GetString($B, $Pos + 1, $len) + '.'
        $Pos += 1 + $len
        if (-not $jumped) { $next = $Pos }
    }
    return [pscustomobject]@{ Name = $name.TrimEnd('.'); Next = $next }
}

# Asks each device directly for its mDNS (Bonjour) name. Phones, Macs, TVs and speakers often answer.
function Get-MdnsNames {
    param([string[]]$Ips, [string]$LocalIp)
    $found = @{}
    $udp = $null
    try {
        $udp = New-Object System.Net.Sockets.UdpClient((New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Parse($LocalIp), 0)))
        foreach ($ip in $Ips) {
            try {
                $o = $ip.Split('.')
                $labels = @($o[3], $o[2], $o[1], $o[0], 'in-addr', 'arpa')
                $q = New-Object System.Collections.Generic.List[byte]
                $q.AddRange([byte[]](0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00))
                foreach ($l in $labels) {
                    $lb = [System.Text.Encoding]::ASCII.GetBytes($l)
                    $q.Add([byte]$lb.Length)
                    $q.AddRange($lb)
                }
                $q.Add(0x00)
                $q.AddRange([byte[]](0x00, 0x0C, 0x00, 0x01))
                $bytes = $q.ToArray()
                [void]$udp.Send($bytes, $bytes.Length, $ip, 5353)
            } catch { }
        }
        $end = (Get-Date).AddSeconds(2.5)
        while ((Get-Date) -lt $end) {
            if ($udp.Available -gt 0) {
                $remote = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
                $b = $udp.Receive([ref]$remote)
                try {
                    if ($b.Length -gt 12) {
                        $qd = ([int]$b[4] * 256) + [int]$b[5]
                        $an = ([int]$b[6] * 256) + [int]$b[7]
                        $pos = 12
                        for ($k = 0; $k -lt $qd; $k++) { $r = Read-DnsLabels $b $pos; $pos = $r.Next + 4 }
                        for ($k = 0; $k -lt $an; $k++) {
                            $r = Read-DnsLabels $b $pos
                            $pos = $r.Next
                            if (($pos + 10) -gt $b.Length) { break }
                            $type = ([int]$b[$pos] * 256) + [int]$b[$pos + 1]
                            $rdlen = ([int]$b[$pos + 8] * 256) + [int]$b[$pos + 9]
                            $rd = $pos + 10
                            if ($type -eq 12) {
                                $nmr = Read-DnsLabels $b $rd
                                $hn = $nmr.Name -replace '\.local$', ''
                                if ($hn) { $found[$remote.Address.ToString()] = $hn; break }
                            }
                            $pos = $rd + $rdlen
                        }
                    }
                } catch { }
            } else { Start-Sleep -Milliseconds 80 }
        }
    } catch { }
    finally { if ($udp) { try { $udp.Close() } catch { } } }
    return $found
}

# Ports to check and what they mean. Level = how worried to be if it is open.
$script:PortInfo = @(
    @{ Port = 21;    Name = 'FTP';               Level = 'WARN'; Why = 'FTP sends passwords in clear text' },
    @{ Port = 22;    Name = 'SSH';               Level = 'INFO'; Why = '' },
    @{ Port = 23;    Name = 'Telnet';            Level = 'FAIL'; Why = 'Telnet is unencrypted and a common way into routers and cameras' },
    @{ Port = 25;    Name = 'SMTP';              Level = 'INFO'; Why = '' },
    @{ Port = 53;    Name = 'DNS';               Level = 'INFO'; Why = '' },
    @{ Port = 80;    Name = 'HTTP';              Level = 'INFO'; Why = '' },
    @{ Port = 110;   Name = 'POP3';              Level = 'INFO'; Why = '' },
    @{ Port = 135;   Name = 'RPC';               Level = 'INFO'; Why = '' },
    @{ Port = 139;   Name = 'NetBIOS';           Level = 'INFO'; Why = '' },
    @{ Port = 443;   Name = 'HTTPS';             Level = 'INFO'; Why = '' },
    @{ Port = 445;   Name = 'SMB file sharing';  Level = 'INFO'; Why = '' },
    @{ Port = 554;   Name = 'RTSP (video)';      Level = 'INFO'; Why = 'camera or media stream' },
    @{ Port = 631;   Name = 'IPP printing';      Level = 'INFO'; Why = '' },
    @{ Port = 1883;  Name = 'MQTT';              Level = 'WARN'; Why = 'smart-home message bus, often left without a password' },
    @{ Port = 3306;  Name = 'MySQL';             Level = 'WARN'; Why = 'database reachable from the network' },
    @{ Port = 3389;  Name = 'Remote Desktop';    Level = 'WARN'; Why = 'RDP is a favorite target for attackers' },
    @{ Port = 5555;  Name = 'Android ADB';       Level = 'FAIL'; Why = 'ADB debugging open gives full control of the device' },
    @{ Port = 5900;  Name = 'VNC';               Level = 'WARN'; Why = 'remote screen control' },
    @{ Port = 7547;  Name = 'TR-069';            Level = 'WARN'; Why = 'ISP management port, has been abused on routers' },
    @{ Port = 8000;  Name = 'HTTP alt';          Level = 'INFO'; Why = '' },
    @{ Port = 8080;  Name = 'HTTP alt';          Level = 'INFO'; Why = '' },
    @{ Port = 8443;  Name = 'HTTPS alt';         Level = 'INFO'; Why = '' },
    @{ Port = 8888;  Name = 'HTTP alt';          Level = 'INFO'; Why = '' },
    @{ Port = 9100;  Name = 'Printer (raw)';     Level = 'INFO'; Why = '' },
    @{ Port = 32400; Name = 'Plex';              Level = 'INFO'; Why = '' }
)

# =============================================================== STEP 1: THIS PC'S NETWORK
Set-Progress 1 'Reading network settings'
Add-Line 'LARPSCANMAX - HOME NETWORK REPORT'
Add-Line ('Computer : {0}' -f $env:COMPUTERNAME)
Add-Line ('Scan time: {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm'))
Add-Line ('Script   : LarpScanMax network scan {0}' -f $ScriptVersion)
Add-Line 'Scope    : this PC and the private network it is connected to. No passwords are tried.'

Add-Section 'THIS PC AND ITS NETWORK'

$cfg = $null
try { $cfg = Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway -ne $null -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1 } catch { }

if (-not $cfg) {
    Add-Result 'WARN' 'Network connection' 'No active network with a default gateway was found. Connect to the home network and run again.'
    $script:NoNetwork = $true
} else {
    $script:NoNetwork = $false
}

$myIp = $null; $gw = $null; $prefix = 24; $ifIndex = 0; $ifAlias = ''; $myMac = ''; $dnsServers = @()
if (-not $script:NoNetwork) {
    $myIp    = [string](@($cfg.IPv4Address)[0].IPAddress)
    $gw      = [string](@($cfg.IPv4DefaultGateway)[0].NextHop)
    $ifIndex = $cfg.InterfaceIndex
    $ifAlias = $cfg.InterfaceAlias
    try { $prefix = (Get-NetIPAddress -InterfaceIndex $ifIndex -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.IPAddress -eq $myIp } | Select-Object -First 1).PrefixLength } catch { $prefix = 24 }
    try { $myMac = ($cfg.NetAdapter.LinkLayerAddress -replace '-', ':').ToUpper() } catch { }
    try { $dnsServers = @($cfg.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses }) } catch { }

    Add-Line ('Adapter     : {0} ({1})' -f $ifAlias, $cfg.NetAdapter.InterfaceDescription)
    Add-Line ('This PC     : {0}/{1}   MAC {2}' -f $myIp, $prefix, $myMac)
    Add-Line ('Gateway     : {0}' -f $gw)
    Add-Line ('DNS servers : {0}' -f ($dnsServers -join ', '))
    try {
        $prof = Get-NetConnectionProfile -InterfaceIndex $ifIndex -ErrorAction Stop | Select-Object -First 1
        Add-Line ('Network     : {0} ({1} profile)' -f $prof.Name, $prof.NetworkCategory)
        if ($prof.NetworkCategory -eq 'Public') {
            Add-Result 'INFO' 'Network profile' 'Windows treats this network as Public (stricter firewall). Fine for shared networks.'
        }
    } catch { }

    if (-not (Test-PrivateIP $myIp)) {
        Add-Result 'WARN' 'Private network' ('{0} is not a private (home/office) address, so the device scan was skipped to stay on your own network.' -f $myIp)
        $script:NoNetwork = $true
    } else {
        Add-Result 'PASS' 'Private network' 'Connected to a private LAN; scanning only this network.'
    }
}

# =============================================================== STEP 2: WI-FI
Set-Progress 5 'Checking Wi-Fi security'
Add-Section 'WI-FI'
$wifiConnected = $false
try {
    $wl = & netsh wlan show interfaces 2>$null
    if ($LASTEXITCODE -eq 0 -and $wl) {
        $ssid = ''; $auth = ''; $cipher = ''; $radio = ''; $signal = ''; $state = ''
        foreach ($l in $wl) {
            if ($l -match '^\s+State\s+:\s+(.+)$')           { $state = $Matches[1].Trim() }
            elseif ($l -match '^\s+SSID\s+:\s+(.+)$')        { $ssid = $Matches[1].Trim() }
            elseif ($l -match '^\s+Authentication\s+:\s+(.+)$') { $auth = $Matches[1].Trim() }
            elseif ($l -match '^\s+Cipher\s+:\s+(.+)$')      { $cipher = $Matches[1].Trim() }
            elseif ($l -match '^\s+Radio type\s+:\s+(.+)$')  { $radio = $Matches[1].Trim() }
            elseif ($l -match '^\s+Signal\s+:\s+(.+)$')      { $signal = $Matches[1].Trim() }
        }
        if ($state -eq 'connected') {
            $wifiConnected = $true
            Add-Line ('Connected to : {0}' -f $ssid)
            Add-Line ('Security     : {0} / {1}' -f $auth, $cipher)
            Add-Line ('Radio / signal: {0} / {1}' -f $radio, $signal)
            if ($auth -match 'Open') { Add-Result 'FAIL' 'Wi-Fi encryption' 'This Wi-Fi network is OPEN (no password). Anyone nearby can read the traffic.' }
            elseif ($auth -match 'WEP') { Add-Result 'FAIL' 'Wi-Fi encryption' 'WEP is broken and can be cracked in minutes. Switch the router to WPA2 or WPA3.' }
            elseif ($cipher -match 'TKIP' -or $auth -match '^WPA-') { Add-Result 'WARN' 'Wi-Fi encryption' ('{0} with {1} is outdated. Use WPA2-AES or WPA3.' -f $auth, $cipher) }
            elseif ($auth -match 'WPA3') { Add-Result 'PASS' 'Wi-Fi encryption' ('{0} - the strongest option.' -f $auth) }
            else { Add-Result 'PASS' 'Wi-Fi encryption' ('{0} / {1}' -f $auth, $cipher) }
        } else {
            Add-Line 'This PC is not connected over Wi-Fi (wired or no Wi-Fi adapter). Skipping connection check.'
        }
    } else {
        Add-Line 'No Wi-Fi adapter or WLAN service on this PC.'
    }

    # Saved Wi-Fi profiles with weak security
    $profLines = & netsh wlan show profiles 2>$null
    $names = @()
    foreach ($l in $profLines) { if ($l -match 'All User Profile\s+:\s+(.+)$') { $names += $Matches[1].Trim() } }
    if ($names.Count -gt 0) {
        $weak = @()
        foreach ($n in $names) {
            $d = & netsh wlan show profile name="$n" 2>$null
            $a = ''
            foreach ($l in $d) { if ($l -match '^\s+Authentication\s+:\s+(.+)$') { $a = $Matches[1].Trim(); break } }
            if ($a -match 'Open' -or $a -match 'WEP') { $weak += ('{0} ({1})' -f $n, $a) }
        }
        Add-Line ('Saved Wi-Fi networks: {0}' -f $names.Count)
        if ($weak.Count -gt 0) {
            Add-Result 'WARN' 'Saved weak Wi-Fi networks' ('{0}. This PC may auto-join open networks. Forget ones you do not need.' -f ($weak -join '; '))
        } else {
            Add-Result 'PASS' 'Saved Wi-Fi networks' 'None of the saved networks are open or WEP.'
        }
    }
} catch {
    Add-Line ('Wi-Fi check could not run: {0}' -f $_.Exception.Message)
}

# containers for later steps
$devices = New-Object System.Collections.ArrayList     # objects: Ip, Mac, Name, Ports (list of ints), Notes
$ssdpHits = @()

# =============================================================== STEP 3: FIND DEVICES
if (-not $script:NoNetwork) {
    Set-Progress 8 'Finding devices on the network'

    # range to sweep: the real subnet if it is /24 or smaller, otherwise the /24 around this PC
    $ipLong = ConvertTo-Long $myIp
    if ($prefix -ge 24 -and $prefix -le 30) {
        $mask = [int64]([math]::Pow(2, 32) - [math]::Pow(2, 32 - $prefix))
        $netStart = $ipLong - ($ipLong % [math]::Pow(2, 32 - $prefix))
        $hostCount = [math]::Pow(2, 32 - $prefix)
        $first = $netStart + 1
        $last  = $netStart + $hostCount - 2
    } else {
        $netStart = $ipLong - ($ipLong % 256)
        $first = $netStart + 1
        $last  = $netStart + 254
    }

    # ping sweep, all at once
    $pings = New-Object System.Collections.ArrayList
    for ($n = $first; $n -le $last; $n++) {
        $ipStr = ConvertTo-IpString $n
        if ($ipStr -eq $myIp) { continue }
        try {
            $p = New-Object System.Net.NetworkInformation.Ping
            $t = $p.SendPingAsync($ipStr, 1000)
            [void]$pings.Add([pscustomobject]@{ Ip = $ipStr; Ping = $p; Task = $t })
        } catch { }
    }
    $deadline = (Get-Date).AddSeconds(8)
    while ((Get-Date) -lt $deadline) {
        $pending = @($pings | Where-Object { -not $_.Task.IsCompleted }).Count
        if ($pending -eq 0) { break }
        Step-Progress 8 10 (1 - ($pending / [math]::Max(1, $pings.Count))) 'Finding devices on the network'
        Start-Sleep -Milliseconds 250
    }
    $pingAlive = @{}
    foreach ($p in $pings) {
        try { if ($p.Task.IsCompleted -and -not $p.Task.IsFaulted -and $p.Task.Result.Status -eq 'Success') { $pingAlive[$p.Ip] = $true } } catch { }
        try { $p.Ping.Dispose() } catch { }
    }

    # the router's ARP table now knows everything that answered (even if it blocks ping)
    Start-Sleep -Milliseconds 500
    $neighbors = @()
    try {
        $neighbors = @(Get-NetNeighbor -AddressFamily IPv4 -InterfaceIndex $ifIndex -ErrorAction Stop |
            Where-Object { (@('Reachable', 'Stale', 'Permanent', 'Delay', 'Probe') -contains [string]$_.State) -and $_.LinkLayerAddress -and $_.LinkLayerAddress -ne '00-00-00-00-00-00' -and $_.LinkLayerAddress -ne 'FF-FF-FF-FF-FF-FF' })
    } catch { }

    $seen = @{}
    foreach ($nb in $neighbors) {
        $ip = $nb.IPAddress
        if (-not (Test-PrivateIP $ip)) { continue }
        if ($ip -eq $myIp) { continue }
        $v = ConvertTo-Long $ip
        if ($v -lt $first -or $v -gt $last) { continue }
        if ($seen.ContainsKey($ip)) { continue }
        $seen[$ip] = $true
        [void]$devices.Add([pscustomobject]@{
            Ip = $ip; Mac = ($nb.LinkLayerAddress -replace '-', ':').ToUpper(); Name = ''
            Vendor = ''; Ports = (New-Object System.Collections.ArrayList); Ping = [bool]$pingAlive.ContainsKey($ip); Notes = (New-Object System.Collections.ArrayList)
        })
    }
    # anything that answered a ping but is missing from ARP (should be rare)
    foreach ($ip in $pingAlive.Keys) {
        if (-not $seen.ContainsKey($ip)) {
            [void]$devices.Add([pscustomobject]@{
                Ip = $ip; Mac = '?'; Name = ''
                Vendor = ''; Ports = (New-Object System.Collections.ArrayList); Ping = $true; Notes = (New-Object System.Collections.ArrayList)
            })
        }
    }
    $sorted = @($devices | Sort-Object { ConvertTo-Long $_.Ip })
    $devices.Clear()
    foreach ($d in $sorted) { [void]$devices.Add($d) }

    # device names
    $i = 0
    foreach ($d in $devices) {
        $i++
        Step-Progress 18 8 ($i / [math]::Max(1, $devices.Count)) ('Looking up names ({0} of {1})' -f $i, $devices.Count)
        $nm = ''
        try {
            $r = Resolve-DnsName -Name $d.Ip -DnsOnly -QuickTimeout -ErrorAction Stop | Where-Object { $_.Type -eq 'PTR' } | Select-Object -First 1
            if ($r) { $nm = [string]$r.NameHost }
        } catch { }
        if (-not $nm) {
            try { $nm = ([System.Net.Dns]::GetHostEntry($d.Ip)).HostName } catch { }
        }
        if ($nm -and $nm -ne $d.Ip) { $d.Name = $nm.TrimEnd('.') }
    }

    # second chance for devices the router could not name: ask them directly (mDNS, then NetBIOS)
    $unnamed = @($devices | Where-Object { -not $_.Name })
    if ($unnamed.Count -gt 0) {
        Set-Progress 24 'Asking devices for their names'
        try {
            $m = Get-MdnsNames -Ips @($unnamed | ForEach-Object { $_.Ip }) -LocalIp $myIp
            foreach ($d in $unnamed) { if ($m.ContainsKey($d.Ip)) { $d.Name = [string]$m[$d.Ip] } }
        } catch { }
        $stillUnnamed = @($devices | Where-Object { -not $_.Name })
        $j = 0
        foreach ($d in $stillUnnamed) {
            $j++
            if ($j -gt 40) { break }
            $nb = Get-NetBiosName -Ip $d.Ip
            if ($nb) { $d.Name = $nb }
        }
    }
    foreach ($d in $devices) { $d.Vendor = Get-VendorName $d.Mac }
}

# =============================================================== STEP 4: PORT SCAN
if (-not $script:NoNetwork -and $devices.Count -gt 0) {
    $i = 0
    foreach ($d in $devices) {
        $i++
        Step-Progress 26 36 (($i - 1) / [math]::Max(1, $devices.Count)) ('Checking open ports ({0} of {1}): {2}' -f $i, $devices.Count, $d.Ip)
        $conns = @()
        foreach ($pi in $script:PortInfo) {
            try {
                $c = New-Object System.Net.Sockets.TcpClient
                $ar = $c.BeginConnect($d.Ip, [int]$pi.Port, $null, $null)
                $conns += [pscustomobject]@{ Port = [int]$pi.Port; Client = $c; Async = $ar }
            } catch { }
        }
        $deadline = (Get-Date).AddMilliseconds(1800)
        while ((Get-Date) -lt $deadline) {
            if (@($conns | Where-Object { -not $_.Async.IsCompleted }).Count -eq 0) { break }
            Start-Sleep -Milliseconds 100
        }
        foreach ($cn in $conns) {
            try { if ($cn.Async.IsCompleted -and $cn.Client.Connected) { [void]$d.Ports.Add($cn.Port) } } catch { }
            try { $cn.Client.Close() } catch { }
        }
    }
}

# =============================================================== STEP 5: ROUTER CHECKS
$routerNotes = New-Object System.Collections.ArrayList
$gwDevice = $null
if (-not $script:NoNetwork) {
    Set-Progress 63 'Checking the router'
    $gwDevice = $devices | Where-Object { $_.Ip -eq $gw } | Select-Object -First 1

    # admin page probe (no login attempted)
    function Get-WebProbe {
        param([string]$Url)
        $result = $null
        try {
            [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12 -bor [System.Net.SecurityProtocolType]::Tls11 -bor [System.Net.SecurityProtocolType]::Tls
            [System.Net.ServicePointManager]::ServerCertificateValidationCallback = { $true }
            $req = [System.Net.HttpWebRequest]::Create($Url)
            $req.Timeout = 4000
            $req.AllowAutoRedirect = $false
            $req.UserAgent = 'LarpScanMax'
            $resp = $null
            try { $resp = $req.GetResponse() }
            catch [System.Net.WebException] { $resp = $_.Exception.Response }
            if ($resp) {
                $title = ''
                try {
                    $sr = New-Object System.IO.StreamReader($resp.GetResponseStream())
                    $buf = New-Object char[] 3000
                    $cnt = $sr.Read($buf, 0, 3000)
                    $txt = ''
                    if ($cnt -gt 0) { $txt = -join $buf[0..($cnt - 1)] }
                    if ($txt -match '(?is)<title[^>]*>(.*?)</title>') { $title = $Matches[1].Trim() }
                    $sr.Close()
                } catch { }
                $result = [pscustomobject]@{
                    Status   = [int]$resp.StatusCode
                    Server   = [string]$resp.Headers['Server']
                    Location = [string]$resp.Headers['Location']
                    Title    = $title
                }
                $resp.Close()
            }
        } catch { }
        finally { [System.Net.ServicePointManager]::ServerCertificateValidationCallback = $null }
        return $result
    }

    $httpProbe = $null; $httpsProbe = $null
    $gwPorts = @()
    if ($gwDevice) { $gwPorts = @($gwDevice.Ports) }
    if ($gwPorts -contains 80)  { Set-Progress 64 'Checking the router admin page'; $httpProbe  = Get-WebProbe ('http://{0}/' -f $gw) }
    if ($gwPorts -contains 443) { Set-Progress 66 'Checking the router admin page'; $httpsProbe = Get-WebProbe ('https://{0}/' -f $gw) }

    # UPnP / SSDP
    Set-Progress 68 'Looking for UPnP devices'
    try {
        $localEp = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Parse($myIp), 0)
        $udp = New-Object System.Net.Sockets.UdpClient($localEp)
        $msg = "M-SEARCH * HTTP/1.1`r`nHOST: 239.255.255.250:1900`r`nMAN: `"ssdp:discover`"`r`nMX: 2`r`nST: ssdp:all`r`n`r`n"
        $bytes = [System.Text.Encoding]::ASCII.GetBytes($msg)
        [void]$udp.Send($bytes, $bytes.Length, '239.255.255.250', 1900)
        $end = (Get-Date).AddSeconds(3.5)
        $hits = @{}
        while ((Get-Date) -lt $end) {
            if ($udp.Available -gt 0) {
                $remote = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
                $data = $udp.Receive([ref]$remote)
                $text = [System.Text.Encoding]::ASCII.GetString($data)
                $rip = $remote.Address.ToString()
                if (-not $hits.ContainsKey($rip)) { $hits[$rip] = New-Object System.Collections.ArrayList }
                [void]$hits[$rip].Add($text)
            } else { Start-Sleep -Milliseconds 100 }
        }
        $udp.Close()
        foreach ($k in $hits.Keys) {
            $all = ($hits[$k] -join "`n")
            $server = ''
            if ($all -match '(?im)^SERVER:\s*(.+)$') { $server = $Matches[1].Trim() }
            $isIgd = ($all -match 'InternetGatewayDevice' -or $all -match 'WANIPConnection' -or $all -match 'WANPPPConnection')
            $ssdpHits += [pscustomobject]@{ Ip = $k; Server = $server; Igd = $isIgd }
        }
    } catch { }

    # DHCP server
    $dhcpServer = ''
    try {
        $nac = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter ('InterfaceIndex = {0}' -f $ifIndex) -ErrorAction Stop
        if ($nac.DHCPEnabled) { $dhcpServer = [string]$nac.DHCPServer }
    } catch { }

    # DNS tests
    Set-Progress 72 'Checking DNS'
    $dnsNote = New-Object System.Collections.ArrayList
    $knownDns = @('1.1.1.1', '1.0.0.1', '8.8.8.8', '8.8.4.4', '9.9.9.9', '149.112.112.112', '208.67.222.222', '208.67.220.220', '94.140.14.14', '94.140.15.15', '4.2.2.1', '4.2.2.2', '4.2.2.3', '4.2.2.4', '185.228.168.9', '185.228.169.9')
    $ispDns = @{ '75.75.75.75' = 'Xfinity (Comcast)'; '75.75.76.76' = 'Xfinity (Comcast)' }
    $nxHijack = $false; $dnsWorks = $false
    try {
        $r = Resolve-DnsName -Name 'example.com' -Type A -DnsOnly -ErrorAction Stop
        if ($r) { $dnsWorks = $true }
    } catch { }
    if ($dnsWorks) {
        try {
            $bogus = ('larpscanmax-{0}.com' -f ([guid]::NewGuid().ToString('N').Substring(0, 12)))
            $r2 = Resolve-DnsName -Name $bogus -Type A -DnsOnly -ErrorAction Stop
            if ($r2 | Where-Object { $_.Type -eq 'A' }) { $nxHijack = $true }
        } catch { }
    }
}

# =============================================================== WRITE: DEVICES + FINDINGS
if (-not $script:NoNetwork) {
    Set-Progress 75 'Checking results'

    Add-Section 'DEVICES ON THE NETWORK'
    Add-Line ('{0} other device(s) found, plus this PC ({1}).' -f $devices.Count, $myIp)
    Add-Line ''
    Add-Line ('{0,-16} {1,-18} {2,-36} {3}' -f 'IP', 'MAC', 'Name', 'Open ports')
    Add-Line ('{0,-16} {1,-18} {2,-36} {3}' -f '--', '---', '----', '----------')
    Add-Line ('{0,-16} {1,-18} {2,-36} {3}' -f $myIp, $myMac, '(this PC)', '-')
    foreach ($d in $devices) {
        $label = $d.Name
        if (-not $label -and $d.Vendor) { $label = ('({0})' -f $d.Vendor) }
        if ($d.Ip -eq $gw) { if ($label) { $label = '[router] ' + $label } else { $label = '[router]' } }
        if ($label.Length -gt 36) { $label = $label.Substring(0, 35) + '~' }
        $portText = '-'
        if ($d.Ports.Count -gt 0) { $portText = (($d.Ports | Sort-Object) -join ',') }
        Add-Line ('{0,-16} {1,-18} {2,-36} {3}' -f $d.Ip, $d.Mac, $label, $portText)
    }

    # devices using randomized (private) MACs
    $randomMac = @($devices | Where-Object { Test-LocallyAdministeredMac ($_.Mac -replace ':', '') })
    Add-Line ''
    if ($randomMac.Count -gt 0) {
        Add-Line ('{0} device(s) use a private/randomized MAC address (normal for modern phones and laptops): {1}' -f $randomMac.Count, (($randomMac | ForEach-Object { $_.Ip }) -join ', '))
    }

    # ---- findings
    Add-Section 'FINDINGS'

    # duplicate MACs = possible ARP spoofing / one device with many addresses
    $dupes = @($devices | Where-Object { $_.Mac -ne '?' } | Group-Object Mac | Where-Object { $_.Count -gt 1 })
    foreach ($g in $dupes) {
        $ips = ($g.Group | ForEach-Object { $_.Ip }) -join ', '
        if ($g.Group | Where-Object { $_.Ip -eq $gw }) {
            Add-Result 'WARN' 'Duplicate MAC address' ('The router MAC also answers for {0}. This can be normal for a router with extra addresses, but it is also how ARP spoofing looks.' -f $ips)
        } else {
            Add-Result 'INFO' 'One device, several addresses' ('MAC {0} answers for {1}. Usually one device with multiple IPs.' -f $g.Name, $ips)
        }
    }
    if ($dupes.Count -eq 0) { Add-Result 'PASS' 'ARP table' 'No duplicate MAC addresses.' }

    # risky ports per device
    $anyPortFinding = $false
    foreach ($d in $devices) {
        foreach ($port in ($d.Ports | Sort-Object)) {
            $pi = $script:PortInfo | Where-Object { $_.Port -eq $port } | Select-Object -First 1
            if (-not $pi) { continue }
            if ($pi.Level -eq 'INFO') { continue }
            $who = $d.Ip
            if ($d.Name) { $who = ('{0} ({1})' -f $d.Ip, $d.Name) }
            if ($d.Ip -eq $gw) { $who = ('{0} [router]' -f $d.Ip) }
            if ($port -eq 1883 -and $d.Ip -eq $gw -and $httpsProbe) {
                Add-Result 'INFO' ('Open port {0} {1}' -f $port, $pi.Name) ('{0} - ISP-supplied routers often run this for their own app or smart-home features. This scan only looks from inside your network, so it cannot say whether it is reachable from the internet. Not a problem on its own; if you use smart-home gear that talks to the router, make sure it needs a password.' -f $who)
            } else {
                Add-Result $pi.Level ('Open port {0} {1}' -f $port, $pi.Name) ('{0} - {1}' -f $who, $pi.Why)
            }
            $anyPortFinding = $true
        }
    }
    if (-not $anyPortFinding) { Add-Result 'PASS' 'Risky open ports' 'None of the devices expose Telnet, FTP, RDP, VNC, ADB or similar.' }

    # SMB on non-PCs and other notes
    $smb = @($devices | Where-Object { $_.Ports -contains 445 })
    if ($smb.Count -gt 0) {
        Add-Result 'INFO' 'File sharing (SMB) on' (($smb | ForEach-Object { $_.Ip }) -join ', ')
    }
    $printers = @($devices | Where-Object { $_.Ports -contains 9100 -or $_.Ports -contains 631 })
    if ($printers.Count -gt 0) {
        Add-Result 'INFO' 'Likely printers' (($printers | ForEach-Object { $_.Ip }) -join ', ')
    }
    $cams = @($devices | Where-Object { $_.Ports -contains 554 })
    if ($cams.Count -gt 0) {
        Add-Result 'INFO' 'Likely cameras / video devices' ((($cams | ForEach-Object { $_.Ip }) -join ', ') + ' (check each one has a strong password)')
    }

    # ---- router section
    Add-Section 'ROUTER'
    Add-Line ('Router address: {0}' -f $gw)
    if ($gwDevice) {
        Add-Line ('Router MAC    : {0}' -f $gwDevice.Mac)
        if ($gwDevice.Name) { Add-Line ('Router name   : {0}' -f $gwDevice.Name) }
        $gp = 'none found'
        if ($gwDevice.Ports.Count -gt 0) { $gp = (($gwDevice.Ports | Sort-Object) -join ', ') }
        Add-Line ('Open ports    : {0}' -f $gp)
    } else {
        Add-Line 'The router did not show up in the device list.'
    }

    # admin page
    if ($httpsProbe) {
        $d = ('HTTPS admin page answers (status {0}' -f $httpsProbe.Status)
        if ($httpsProbe.Server) { $d += (', server {0}' -f $httpsProbe.Server) }
        $d += ')'
        if ($httpsProbe.Title) { $d += (' - page title: {0}' -f $httpsProbe.Title) }
        Add-Result 'PASS' 'Router admin over HTTPS' $d
    }
    if ($httpProbe) {
        $redirectsToHttps = ($httpProbe.Location -match '^https://')
        if ($redirectsToHttps) {
            Add-Result 'PASS' 'Router admin over HTTP' 'Plain HTTP redirects to HTTPS.'
        } elseif ($httpsProbe) {
            Add-Result 'INFO' 'Router admin over HTTP' 'The admin page is also reachable over plain HTTP. This is common on home routers. Log in using https:// so the password is encrypted; the risk is only someone already on your network watching a login typed over http.'
        } else {
            $d = ('The admin page only uses plain HTTP (status {0}' -f $httpProbe.Status)
            if ($httpProbe.Server) { $d += (', server {0}' -f $httpProbe.Server) }
            $d += '). This is common on home routers but means the login is not encrypted on the LAN.'
            Add-Result 'WARN' 'Router admin over HTTP' $d
            if ($httpProbe.Title) { Add-Line ('  Page title: {0}' -f $httpProbe.Title) }
        }
    }
    if (-not $httpProbe -and -not $httpsProbe) {
        Add-Result 'INFO' 'Router admin page' 'No web admin page answered on ports 80 or 443.'
    }
    if ($gwDevice -and ($gwDevice.Ports -contains 23)) {
        Add-Result 'FAIL' 'Router Telnet' 'Telnet is open on the router. Turn it off in the router settings.'
    }
    if ($gwDevice -and ($gwDevice.Ports -contains 7547)) {
        Add-Result 'WARN' 'Router TR-069' 'Port 7547 is open to the LAN. This is the ISP management service.'
    }

    # UPnP
    $igd = @($ssdpHits | Where-Object { $_.Igd })
    if ($igd.Count -gt 0) {
        $who = ($igd | ForEach-Object { $_.Ip }) -join ', '
        Add-Result 'WARN' 'UPnP is on' ('{0} answers as an Internet Gateway (UPnP). UPnP lets any program on the network open ports to the internet. Turn it off if nothing needs it.' -f $who)
    } else {
        Add-Result 'PASS' 'UPnP' 'No router UPnP gateway answered.'
    }
    if ($ssdpHits.Count -gt 0) {
        Add-Line ('  Devices answering UPnP/SSDP: {0}' -f (($ssdpHits | ForEach-Object { $_.Ip }) -join ', '))
    }

    # DNS
    if ($dnsServers.Count -eq 0) {
        Add-Result 'INFO' 'DNS servers' 'None reported.'
    } else {
        $oddDns = @()
        foreach ($ds in $dnsServers) {
            if (-not (Test-PrivateIP $ds) -and ($knownDns -notcontains $ds)) { $oddDns += $ds }
        }
        $ispOnly = @($oddDns | Where-Object { $ispDns.ContainsKey($_) })
        if ($ispOnly.Count -gt 0 -and $ispOnly.Count -eq $oddDns.Count) {
            Add-Result 'PASS' 'DNS servers' ('{0} - your ISP ({1})' -f ($dnsServers -join ', '), $ispDns[$ispOnly[0]])
        } elseif ($oddDns.Count -gt 0) {
            $lvl = 'WARN'
            if ($dnsWorks -and -not $nxHijack) { $lvl = 'INFO' }
            Add-Result $lvl 'DNS servers' ('{0} - not your router and not a well-known public DNS. Usually this is your ISP. Only worth a look if you did not set it yourself.' -f ($oddDns -join ', '))
        } else {
            Add-Result 'PASS' 'DNS servers' ($dnsServers -join ', ')
        }
    }
    if ($dnsWorks) {
        if ($nxHijack) {
            Add-Result 'WARN' 'DNS hijack test' 'A made-up website name resolved to an address. The DNS service is redirecting failed lookups (common with some ISPs, but also how DNS hijacking works).'
        } else {
            Add-Result 'PASS' 'DNS hijack test' 'Made-up website names correctly fail to resolve.'
        }
    } else {
        Add-Result 'INFO' 'DNS test' 'Could not run (no internet or DNS not answering).'
    }

    # DHCP
    if ($dhcpServer) {
        if ($dhcpServer -eq $gw) { Add-Result 'PASS' 'DHCP server' ('{0} (the router)' -f $dhcpServer) }
        else { Add-Result 'WARN' 'DHCP server' ('{0} is not the router ({1}). Could be a second router or access point, or a rogue DHCP server.' -f $dhcpServer, $gw) }
    }
}

# =============================================================== STEP 6: COMPARE WITH LAST SCAN
Set-Progress 85 'Comparing with the last scan'
Add-Section 'CHANGES SINCE LAST SCAN'
if ($script:NoNetwork) {
    Add-Line 'No network scan was done, so nothing to compare.'
} else {
    try {
        $baseDir = Join-Path $env:ProgramData 'LarpScanMax'
        if (-not (Test-Path $baseDir)) { New-Item -ItemType Directory -Path $baseDir -Force | Out-Null }
        $netId = 'unknown'
        if ($gwDevice -and $gwDevice.Mac -ne '?') { $netId = ($gwDevice.Mac -replace ':', '') } else { $netId = ($gw -replace '\.', '_') }
        $baseFile = Join-Path $baseDir ('net_{0}.json' -f $netId)

        $current = @()
        foreach ($d in $devices) {
            $current += [pscustomobject]@{ Mac = $d.Mac; Ip = $d.Ip; Name = $d.Name; Ports = @($d.Ports | Sort-Object) }
        }

        if (Test-Path $baseFile) {
            $old = Get-Content $baseFile -Raw | ConvertFrom-Json
            $oldDevs = @($old.Devices)
            Add-Line ('Compared with the scan from {0}.' -f $old.Saved)
            $newOnes = @(); $gone = @(); $portChanges = @(); $ipChanges = @()
            foreach ($c in $current) {
                $match = $oldDevs | Where-Object { $_.Mac -eq $c.Mac -and $c.Mac -ne '?' } | Select-Object -First 1
                if (-not $match) { $newOnes += $c }
                else {
                    if ($match.Ip -ne $c.Ip) { $ipChanges += ('{0}: {1} -> {2}' -f $c.Mac, $match.Ip, $c.Ip) }
                    $added = @($c.Ports | Where-Object { @($match.Ports) -notcontains $_ })
                    if ($added.Count -gt 0) { $portChanges += ('{0}: new open port(s) {1}' -f $c.Ip, ($added -join ',')) }
                }
            }
            foreach ($o in $oldDevs) {
                if (-not ($current | Where-Object { $_.Mac -eq $o.Mac })) { $gone += $o }
            }
            if ($newOnes.Count -gt 0) {
                foreach ($n in $newOnes) {
                    $nm = ''
                    if ($n.Name) { $nm = (' ({0})' -f $n.Name) }
                    if (Test-LocallyAdministeredMac ($n.Mac -replace ':', '')) {
                        Add-Result 'INFO' 'New device (private MAC)' ('{0}{1}  MAC {2}. Phones, tablets and laptops use a private address that can change, so a known device can look new. Check your router device list if unsure.' -f $n.Ip, $nm, $n.Mac)
                    } else {
                        Add-Result 'WARN' 'New device' ('{0}{1}  MAC {2}. Make sure you know what this is.' -f $n.Ip, $nm, $n.Mac)
                    }
                }
            } else { Add-Result 'PASS' 'New devices' 'None since the last scan.' }
            if ($gone.Count -gt 0) {
                Add-Result 'INFO' 'Devices not seen this time' ((($gone | ForEach-Object { '{0} ({1})' -f $_.Ip, $_.Mac }) -join '; ') + ' (may just be powered off)')
            }
            foreach ($pc in $portChanges) { Add-Result 'WARN' 'Ports changed' $pc }
            foreach ($ic in $ipChanges) { Add-Result 'INFO' 'Address changed' $ic }
        } else {
            Add-Line 'First scan of this network. A baseline was saved; the next scan will show what changed.'
        }

        $save = [pscustomobject]@{ Saved = (Get-Date -Format 'yyyy-MM-dd HH:mm'); Gateway = $gw; Devices = $current }
        $save | ConvertTo-Json -Depth 5 | Set-Content -Path $baseFile -Encoding ASCII
    } catch {
        Add-Line ('Comparison could not run: {0}' -f $_.Exception.Message)
    }
}

# =============================================================== STEP 7: SUMMARY + REPORT
Set-Progress 92 'Writing the report'
$fail = @($script:Results | Where-Object { $_.Level -eq 'FAIL' }).Count
$warn = @($script:Results | Where-Object { $_.Level -eq 'WARN' }).Count
$pass = @($script:Results | Where-Object { $_.Level -eq 'PASS' }).Count

if ($script:NoNetwork) { $verdict = 'NOT SCANNED - no private network connection' }
elseif ($fail -gt 0)   { $verdict = 'PROBLEMS FOUND - see FAIL items below' }
elseif ($warn -gt 0)   { $verdict = 'MOSTLY OK - a few things to look at' }
else                   { $verdict = 'LOOKS GOOD - nothing risky found' }

Add-Section 'SUMMARY'
Add-Line ('NETWORK SCAN: {0}' -f $verdict)
Add-Line ('RESULT: {0} FAIL, {1} WARN, {2} PASS' -f $fail, $warn, $pass)
if ($fail -gt 0 -or $warn -gt 0) {
    Add-Line ''
    foreach ($r in ($script:Results | Where-Object { $_.Level -eq 'FAIL' })) { Add-Line ('  [FAIL] {0}: {1}' -f $r.Name, $r.Detail) }
    foreach ($r in ($script:Results | Where-Object { $_.Level -eq 'WARN' })) { Add-Line ('  [WARN] {0}: {1}' -f $r.Name, $r.Detail) }
}
$infoItems = @($script:Results | Where-Object { $_.Level -eq 'INFO' })
if ($infoItems.Count -gt 0) {
    Add-Line ''
    Add-Line 'Notes (not problems):'
    foreach ($r in $infoItems) { Add-Line ('  [INFO] {0}: {1}' -f $r.Name, $r.Detail) }
}
Add-Line ''
Add-Line 'Notes: only devices that answer on the local network are listed. Sleeping devices, and'
Add-Line 'devices on guest or other networks, can be missed. This scan does not test the router from'
Add-Line 'the internet side and never tries to log in anywhere.'
Add-Line ('Scan took {0:0} minute(s).' -f ((Get-Date) - $script:Started).TotalMinutes)

$stamp = Get-Date -Format 'yyyy-MM-dd_HHmm'
$ReportPath = Join-Path $OutDir ('LarpScanMax_Network_{0}_{1}.txt' -f $env:COMPUTERNAME, $stamp)

# put the verdict at the very top of the file
$top = New-Object System.Collections.ArrayList
[void]$top.Add($script:Lines[0])
[void]$top.Add(('NETWORK SCAN: {0}' -f $verdict))
for ($k = 1; $k -lt $script:Lines.Count; $k++) { [void]$top.Add($script:Lines[$k]) }
[IO.File]::WriteAllLines($ReportPath, [string[]]$top.ToArray(), (New-Object System.Text.UTF8Encoding($false)))

if (Test-Path $ReportPath) { Set-Done }
if (-not $ProgressFile) {
    Write-Host ('Report saved to {0}' -f $ReportPath)
    Start-Sleep -Seconds 5
}
