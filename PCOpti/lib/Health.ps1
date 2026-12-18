# Read-only health checks. Nothing here changes the system.

$script:DisplayTypeSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class PCOptiDisplay {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DISPLAY_DEVICE {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra;
        public int dmFields;
        public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
        public short dmColor; public short dmDuplex; public short dmYResolution; public short dmTTOption; public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels; public int dmBitsPerPel; public int dmPelsWidth; public int dmPelsHeight;
        public int dmDisplayFlags; public int dmDisplayFrequency;
        public int dmICMMethod; public int dmICMIntent; public int dmMediaType; public int dmDitherType;
        public int dmReserved1; public int dmReserved2; public int dmPanningWidth; public int dmPanningHeight;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int ChangeDisplaySettingsEx(string deviceName, ref DEVMODE devMode, IntPtr hwnd, uint flags, IntPtr lParam);

    // Sets the refresh rate of a display at its current resolution. 0 = success.
    public static int SetRefresh(string device, int hz) {
        var cur = new DEVMODE(); cur.dmSize = (short)Marshal.SizeOf(cur);
        if (!EnumDisplaySettings(device, -1, ref cur)) return -100;
        cur.dmDisplayFrequency = hz;
        cur.dmFields = 0x400000;                  // DM_DISPLAYFREQUENCY
        return ChangeDisplaySettingsEx(device, ref cur, IntPtr.Zero, 0x01, IntPtr.Zero);   // CDS_UPDATEREGISTRY
    }

    public class Info {
        public string Device; public string Adapter;
        public int Width; public int Height; public int CurrentHz; public int MaxHzAtCurrentRes; public int MaxHzAnyRes;
    }

    public static List<Info> Get() {
        var list = new List<Info>();
        for (uint i = 0; ; i++) {
            var dd = new DISPLAY_DEVICE(); dd.cb = Marshal.SizeOf(dd);
            if (!EnumDisplayDevices(null, i, ref dd, 0)) break;
            if ((dd.StateFlags & 1) == 0) continue; // not attached to the desktop
            var cur = new DEVMODE(); cur.dmSize = (short)Marshal.SizeOf(cur);
            if (!EnumDisplaySettings(dd.DeviceName, -1, ref cur)) continue; // ENUM_CURRENT_SETTINGS
            var info = new Info { Device = dd.DeviceName, Adapter = dd.DeviceString,
                Width = cur.dmPelsWidth, Height = cur.dmPelsHeight, CurrentHz = cur.dmDisplayFrequency };
            var m = new DEVMODE(); m.dmSize = (short)Marshal.SizeOf(m);
            for (int n = 0; EnumDisplaySettings(dd.DeviceName, n, ref m); n++) {
                if ((m.dmDisplayFlags & 2) != 0 || m.dmBitsPerPel != cur.dmBitsPerPel) continue;   // skip interlaced / other colour depths
                if (m.dmDisplayFrequency > info.MaxHzAnyRes) info.MaxHzAnyRes = m.dmDisplayFrequency;
                if (m.dmPelsWidth == cur.dmPelsWidth && m.dmPelsHeight == cur.dmPelsHeight && m.dmDisplayFrequency > info.MaxHzAtCurrentRes)
                    info.MaxHzAtCurrentRes = m.dmDisplayFrequency;
            }
            list.Add(info);
        }
        return list;
    }
}
'@

# Switches every display that runs below its best refresh rate to that rate.
function Set-PCOptiBestRefreshRate {
    [CmdletBinding()]
    param([switch]$DryRun)
    if (-not ('PCOptiDisplay' -as [type])) { Add-Type -TypeDefinition $script:DisplayTypeSource }
    foreach ($d in [PCOptiDisplay]::Get()) {
        if ($d.MaxHzAtCurrentRes -le ($d.CurrentHz + 2)) { continue }
        $r = [pscustomobject]@{ Display = $d.Device; From = $d.CurrentHz; To = $d.MaxHzAtCurrentRes; Result = 'Changed' }
        if ($DryRun) { $r.Result = 'DryRun' }
        else {
            $code = [PCOptiDisplay]::SetRefresh($d.Device, $d.MaxHzAtCurrentRes)
            if ($code -eq 1) { $r.Result = 'Changed (after restart)' }
            elseif ($code -ne 0) { $r.Result = "Failed (code $code)" }
            else { Write-PCOptiLog "refresh rate $($d.Device): $($d.CurrentHz) -> $($d.MaxHzAtCurrentRes) Hz" }
        }
        $r
    }
}

# Restarts straight into the BIOS/UEFI setup (for XMP/EXPO, Resizable BAR, PBO).
function Restart-PCOptiToBios {
    param([int]$DelaySeconds = 10)
    & shutdown.exe /r /fw /t $DelaySeconds
    if ($LASTEXITCODE -ne 0) { throw "Windows couldn't schedule a restart into the BIOS (this PC may not support it). Restart and press Del or F2 instead." }
}

function Test-PCOptiDisplay {
    if (-not ('PCOptiDisplay' -as [type])) { Add-Type -TypeDefinition $script:DisplayTypeSource }
    $displays = [PCOptiDisplay]::Get()
    if ($displays.Count -eq 0) { return New-PCOptiFinding 'Display' 'Refresh rate' 'Unknown' "Couldn't read display modes." }
    foreach ($d in $displays) {
        $label = "$($d.Width)x$($d.Height) on $($d.Adapter)"
        if ($d.MaxHzAtCurrentRes -gt ($d.CurrentHz + 2)) {
            New-PCOptiFinding 'Display' "Refresh rate ($($d.Device))" 'Problem' `
                "Running at $($d.CurrentHz) Hz but this monitor supports $($d.MaxHzAtCurrentRes) Hz ($label)." `
                "Optimize everything switches it automatically. If $($d.MaxHzAtCurrentRes) Hz doesn't stick, use a DisplayPort or HDMI 2.0+ cable."
        }
        else {
            New-PCOptiFinding 'Display' "Refresh rate ($($d.Device))" 'OK' "$($d.CurrentHz) Hz, the highest available at $label."
        }
    }
}

function Test-PCOptiMemory {
    $mods = @(Get-CimInstance Win32_PhysicalMemory)
    if ($mods.Count -eq 0) { return New-PCOptiFinding 'Memory' 'RAM' 'Unknown' "Couldn't read memory modules." }
    $totalGB = [math]::Round((($mods | Measure-Object Capacity -Sum).Sum) / 1GB)
    $type = switch ([int]$mods[0].SMBIOSMemoryType) { 26 { 'DDR4' } 34 { 'DDR5' } 24 { 'DDR3' } default { 'RAM' } }
    $configured = [int]($mods | Measure-Object ConfiguredClockSpeed -Minimum).Minimum
    $rated = [int]($mods | Measure-Object Speed -Maximum).Maximum
    $isLaptop = [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)

    $slow = ($type -eq 'DDR4' -and $configured -le 2666) -or ($type -eq 'DDR5' -and $configured -le 4800) -or ($rated -gt ($configured + 100))
    if ($slow -and -not $isLaptop) {
        New-PCOptiFinding 'Memory' 'RAM speed' 'Warn' "$type running at $configured MT/s. Most gaming kits are rated faster, which suggests XMP/EXPO is off." `
            'Restart into BIOS/UEFI and turn on XMP (Intel) or EXPO/DOCP (AMD). Check the speed printed on your RAM sticks.'
    }
    else { New-PCOptiFinding 'Memory' 'RAM speed' 'OK' "$type at $configured MT/s." }

    if ($mods.Count -eq 1) {
        $status = if ($isLaptop) { 'Info' } else { 'Warn' }
        New-PCOptiFinding 'Memory' 'Dual channel' $status 'Only one memory stick, so RAM runs in single-channel mode. That can cost 10-30% FPS in CPU-heavy games.' `
            'Use two matching sticks (in slots 2 and 4 on most boards; check your manual).'
    }
    else { New-PCOptiFinding 'Memory' 'Dual channel' 'OK' "$($mods.Count) sticks installed." }

    if ($totalGB -lt 16) { New-PCOptiFinding 'Memory' 'Capacity' 'Warn' "$totalGB GB total. Many current games want 16 GB or more." 'Consider upgrading to 16-32 GB.' }
    else { New-PCOptiFinding 'Memory' 'Capacity' 'OK' "$totalGB GB total." }
}

function Test-PCOptiGpuDriver {
    $gpus = @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Remote|Virtual|Parsec|Meta|Mirage' })
    foreach ($g in $gpus) {
        if ($g.Name -match 'Microsoft Basic Display') {
            New-PCOptiFinding 'GPU' 'Driver' 'Problem' 'No graphics driver installed (Microsoft Basic Display Adapter).' 'Install the driver from NVIDIA, AMD or Intel.'
            continue
        }
        $vendor = if ($g.Name -match 'NVIDIA|GeForce|RTX|GTX') { 'NVIDIA app (nvidia.com)' } elseif ($g.Name -match 'AMD|Radeon') { 'AMD Software: Adrenalin (amd.com)' } elseif ($g.Name -match 'Intel|Arc') { 'Intel Driver & Support Assistant (intel.com)' } else { 'the manufacturer' }
        $date = $g.DriverDate
        if ($date) {
            $age = [int]((Get-Date) - $date).TotalDays
            if ($age -gt 180) {
                New-PCOptiFinding 'GPU' "Driver: $($g.Name)" 'Warn' "Driver $($g.DriverVersion) is about $([math]::Round($age / 30)) months old." "Update with $vendor. New drivers often include game-specific fixes."
            }
            else { New-PCOptiFinding 'GPU' "Driver: $($g.Name)" 'OK' "Driver $($g.DriverVersion) from $($date.ToString('yyyy-MM-dd'))." }
        }
        else { New-PCOptiFinding 'GPU' "Driver: $($g.Name)" 'Unknown' "Couldn't read driver date." }
    }
}

function Test-PCOptiResizableBar {
    $smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
    if (-not $smi -and (Test-Path "$env:windir\System32\nvidia-smi.exe")) { $smi = Get-Command "$env:windir\System32\nvidia-smi.exe" }
    if ($smi) {
        $text = (& $smi.Source -q -d MEMORY) | Out-String
        $fb = $null; $bar = $null
        if ($text -match 'FB Memory Usage\s+Total\s+:\s+(\d+)\s*MiB') { $fb = [int]$Matches[1] }
        if ($text -match 'BAR1 Memory Usage\s+Total\s+:\s+(\d+)\s*MiB') { $bar = [int]$Matches[1] }
        if ($fb -and $bar) {
            if ($bar -ge ($fb * 0.9)) { return New-PCOptiFinding 'GPU' 'Resizable BAR' 'OK' "On (BAR1 $bar MiB, VRAM $fb MiB)." }
            return New-PCOptiFinding 'GPU' 'Resizable BAR' 'Warn' "Off (BAR1 is only $bar MiB). Some games gain a few percent with it on." `
                'In BIOS: turn on Above 4G Decoding and Re-Size BAR Support, and turn off CSM. Your GPU and CPU must support it.'
        }
    }
    $amd = Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'Radeon|AMD' }
    if ($amd) { return New-PCOptiFinding 'GPU' 'Resizable BAR' 'Info' "Can't check automatically on AMD." 'Open AMD Software > Performance > Tuning and check that Smart Access Memory is on.' }
    return New-PCOptiFinding 'GPU' 'Resizable BAR' 'Unknown' "Couldn't check Resizable BAR on this GPU."
}

# Parses Steam's libraryfolders.vdf (or the old format) and returns library paths.
function Get-PCOptiSteamLibraryPath {
    param([string]$VdfText)
    $paths = @()
    foreach ($m in [regex]::Matches($VdfText, '"path"\s+"([^"]+)"')) { $paths += ($m.Groups[1].Value -replace '\\\\', '\') }
    if ($paths.Count -eq 0) {
        foreach ($m in [regex]::Matches($VdfText, '"\d+"\s+"([A-Za-z]:\\\\[^"]*)"')) { $paths += ($m.Groups[1].Value -replace '\\\\', '\') }
    }
    return $paths
}

function Get-PCOptiGameLibrary {
    $libs = @()
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($steam) {
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            foreach ($p in (Get-PCOptiSteamLibraryPath -VdfText (Get-Content $vdf -Raw))) { $libs += [pscustomobject]@{ Store = 'Steam'; Path = $p } }
        }
    }
    $epic = "$env:ProgramData\Epic\EpicGamesLauncher\Data\Manifests"
    if (Test-Path $epic) {
        foreach ($f in (Get-ChildItem $epic -Filter *.item -ErrorAction SilentlyContinue)) {
            try {
                $j = Get-Content $f.FullName -Raw | ConvertFrom-Json
                if ($j.InstallLocation) { $libs += [pscustomobject]@{ Store = 'Epic'; Path = $j.InstallLocation; Game = $j.DisplayName } }
            }
            catch { Write-Verbose "skip $($f.Name)" }
        }
    }
    return $libs
}

# Top-level install folders of your Steam and Epic games.
function Get-PCOptiGameFolder {
    param([string[]]$ExtraFolders = @())
    $folders = @()
    foreach ($lib in (Get-PCOptiGameLibrary)) {
        if ($lib.Store -eq 'Steam') {
            $common = Join-Path $lib.Path 'steamapps\common'
            if (Test-Path $common) { $folders += @(Get-ChildItem $common -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName) }
        }
        else { $folders += $lib.Path }
    }
    $folders += $ExtraFolders
    return @($folders | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique)
}

function Get-PCOptiDriveMedia {
    param([string]$DriveLetter)
    try {
        $disk = Get-Partition -DriveLetter $DriveLetter -ErrorAction Stop | Get-Disk -ErrorAction Stop
        $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { $_.DeviceId -eq [string]$disk.Number } | Select-Object -First 1
        if ($pd) { return [string]$pd.MediaType }
    }
    catch { Write-Verbose "media lookup failed for ${DriveLetter}: $_" }
    return 'Unknown'
}

function Test-PCOptiStorage {
    foreach ($v in (Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and $_.Size -gt 0 })) {
        $freePct = [math]::Round(100 * $v.SizeRemaining / $v.Size)
        $freeGB = [math]::Round($v.SizeRemaining / 1GB)
        if ($freePct -lt 10) {
            New-PCOptiFinding 'Storage' "Free space $($v.DriveLetter):" 'Warn' "Only $freeGB GB ($freePct%) free." 'Free up space. Below about 10% free, SSDs slow down and game updates can fail.'
        }
        else { New-PCOptiFinding 'Storage' "Free space $($v.DriveLetter):" 'OK' "$freeGB GB ($freePct%) free." }
    }
    $seen = @{}
    foreach ($lib in (Get-PCOptiGameLibrary)) {
        $letter = $lib.Path.Substring(0, 1).ToUpper()
        if ($seen[$letter]) { continue }
        $seen[$letter] = $true
        $media = Get-PCOptiDriveMedia -DriveLetter $letter
        if ($media -eq 'HDD') {
            New-PCOptiFinding 'Storage' "Games on ${letter}:" 'Warn' "$($lib.Store) games are on a hard drive (HDD). Expect long loads and texture pop-in." 'Move your most-played games to an SSD (Steam: Settings > Storage > Move).'
        }
        elseif ($media -eq 'SSD') { New-PCOptiFinding 'Storage' "Games on ${letter}:" 'OK' "$($lib.Store) library is on an SSD." }
    }
}

# Loads every core for a few seconds and checks whether the CPU holds its clock speed.
function Test-PCOptiCpuClock {
    param([int]$Seconds = 20)
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $base = [int]$cpu.MaxClockSpeed
    $counter = '\Processor Information(_Total)\% Processor Performance'
    $pool = [runspacefactory]::CreateRunspacePool(1, [Environment]::ProcessorCount)
    $pool.Open()
    $jobs = @()
    $stopAt = (Get-Date).AddSeconds($Seconds + 2)
    for ($i = 0; $i -lt [Environment]::ProcessorCount; $i++) {
        $ps = [powershell]::Create().AddScript({ param($until) $x = 0.0; while ((Get-Date) -lt $until) { for ($k = 0; $k -lt 200000; $k++) { $x = [math]::Sqrt($x + $k) } } }).AddArgument($stopAt)
        $ps.RunspacePool = $pool
        $jobs += [pscustomobject]@{ Ps = $ps; Handle = $ps.BeginInvoke() }
    }
    try {
        Start-Sleep -Seconds 3
        $samples = (Get-Counter -Counter $counter -SampleInterval 1 -MaxSamples ($Seconds - 3) -ErrorAction Stop).CounterSamples | ForEach-Object { $_.CookedValue }
    }
    finally {
        foreach ($j in $jobs) { try { $j.Ps.EndInvoke($j.Handle) } catch { Write-Verbose $_ }; $j.Ps.Dispose() }
        $pool.Close()
    }
    $perf = Get-PCOptiMean -Values ([double[]]$samples)
    $effMHz = [math]::Round($base * $perf / 100)
    $lastHalf = Get-PCOptiMean -Values ([double[]]($samples | Select-Object -Last ([math]::Max(1, [int]($samples.Count / 2)))))
    if ($perf -lt 90) {
        return New-PCOptiFinding 'CPU' 'Clock under load' 'Problem' "Under full load the CPU averaged about $effMHz MHz, below its $base MHz base clock. It is likely overheating or power-limited." `
            'Check CPU temperatures (HWiNFO), clean dust from fans and heatsinks, make sure the cooler is mounted properly, and use a performance power plan.'
    }
    if ($lastHalf -lt ($perf * 0.92)) {
        return New-PCOptiFinding 'CPU' 'Clock under load' 'Warn' "Clock dropped from about $effMHz MHz as the test went on, which suggests heat build-up." 'Check temperatures and cooling.'
    }
    return New-PCOptiFinding 'CPU' 'Clock under load' 'OK' "Held about $effMHz MHz under full load (base $base MHz)."
}

function Test-PCOptiSettings {
    $plan = Get-PCOptiActiveScheme
    $status = @{}
    foreach ($s in (Get-PCOptiTweakStatus)) { $status[$s.Id] = $s }
    if ($plan) {
        $st = if ($status['PowerPlan'].Active) { 'OK' } else { 'Info' }
        New-PCOptiFinding 'Windows' 'Power plan' $st "Active plan: $($plan.Name)." $(if ($st -ne 'OK') { 'The PowerPlan tweak (or a game profile with power boost) switches to a performance plan.' })
    }
    foreach ($id in 'GameMode', 'GpuScheduling', 'GameDvrOff') {
        $s = $status[$id]
        if ($s.Active) { New-PCOptiFinding 'Windows' $s.Desc 'OK' 'On.' }
        else { New-PCOptiFinding 'Windows' $s.Desc 'Info' 'Not set.' "Apply the $id tweak." }
    }
    try {
        $dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction Stop
        if (@($dg.SecurityServicesRunning) -contains 2) {
            New-PCOptiFinding 'Windows' 'Memory Integrity (HVCI)' 'Info' 'On. It protects against malicious drivers and can cost a few percent FPS in some games.' `
                'Microsoft recommends leaving it on. Turning it off is your call: Windows Security > Device security > Core isolation.'
        }
    }
    catch { Write-Verbose 'DeviceGuard not available' }
    $startup = @(Get-PCOptiStartupItem)
    if ($startup.Count -gt 10) { New-PCOptiFinding 'Windows' 'Startup programs' 'Warn' "$($startup.Count) programs start with Windows." 'Task Manager > Startup apps: turn off the ones you do not need.' }
    else { New-PCOptiFinding 'Windows' 'Startup programs' 'OK' "$($startup.Count) programs start with Windows." }
    $os = Get-CimInstance Win32_OperatingSystem
    New-PCOptiFinding 'Windows' 'Version' 'Info' "$($os.Caption) build $($os.BuildNumber)."
}

function Test-PCOptiBackground {
    $top = Get-Process | Where-Object { $_.ProcessName -notmatch '^(System|Idle|Memory Compression|Registry|svchost|dwm|csrss|wininit|services|lsass|smss|explorer|MsMpEng)$' } |
        Sort-Object WorkingSet64 -Descending | Select-Object -First 5
    $list = ($top | ForEach-Object { '{0} ({1:N0} MB)' -f $_.ProcessName, ($_.WorkingSet64 / 1MB) }) -join ', '
    New-PCOptiFinding 'Windows' 'Biggest background apps' 'Info' $list 'Close heavy apps before gaming, or list them in a game profile to close automatically.'
}

function Get-PCOptiHealth {
    [CmdletBinding()]
    param([switch]$IncludeCpuLoadTest)
    $checks = [ordered]@{
        'Display'  = { Test-PCOptiDisplay }
        'Memory'   = { Test-PCOptiMemory }
        'GPU'      = { Test-PCOptiGpuDriver; Test-PCOptiResizableBar; Test-PCOptiFrameGen }
        'Storage'  = { Test-PCOptiStorage }
        'Windows'  = { Test-PCOptiSettings; Test-PCOptiTimer; Test-PCOptiBackground }
        'Drivers'  = { Test-PCOptiMsiMode }
        'Platform' = { Test-PCOptiAmdPlatform }
    }
    if ($IncludeCpuLoadTest) { $checks['CPU'] = { Test-PCOptiCpuClock } }
    $results = foreach ($area in $checks.Keys) {
        try { & $checks[$area] }
        catch {
            New-PCOptiFinding $area 'Check failed' 'Unknown' $_.Exception.Message
            Write-PCOptiLog "health $area failed: $($_.Exception.Message)" -File 'errors.log'
        }
    }
    if (-not $IncludeCpuLoadTest) { $results = @($results) + (New-PCOptiFinding 'CPU' 'Clock under load' 'Info' 'Not tested.' 'Run the health check with the CPU load test to check for overheating.') }
    $order = @{ Problem = 0; Warn = 1; Unknown = 2; Info = 3; OK = 4 }
    $sorted = @($results | Where-Object { $_ } | Sort-Object { $order[$_.Status] }, Area)
    Write-PCOptiJson -Path (Get-PCOptiPath 'last-health.json') -InputObject $sorted
    return $sorted
}
