# Hardware detection and feature compatibility. Read at launch; features that
# don't apply to this PC are greyed out in the window and refused by the commands.

$script:SystemInfo = $null

function Get-PCOptiGpuVendor {
    param([string]$Name)
    if ($Name -match 'NVIDIA|GeForce|RTX|GTX|Quadro') { return 'NVIDIA' }
    if ($Name -match 'AMD|Radeon') { return 'AMD' }
    if ($Name -match 'Intel') { return 'Intel' }
    return 'Other'
}

function Get-PCOptiSystemInfo {
    [CmdletBinding()]
    param([switch]$Refresh)
    if ($script:SystemInfo -and -not $Refresh) { return $script:SystemInfo }
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $cpu = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    $mem = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch 'Remote|Virtual|Parsec|Mirage|Basic Display' } | ForEach-Object {
            $vendor = Get-PCOptiGpuVendor -Name $_.Name
            $gen = 0
            if ($_.Name -match 'RTX\s*(\d{2})\d{2}') { $gen = [int]$Matches[1] }
            [pscustomobject]@{ Name = $_.Name.Trim(); Vendor = $vendor; RtxGeneration = $gen; Driver = $_.DriverVersion }
        })
    # Dedicated card first: Ryzen CPUs also show a small built-in "AMD Radeon(TM) Graphics".
    $primary = $gpus | Sort-Object { switch ($_.Vendor) { 'NVIDIA' { 0 } 'AMD' { if ($_.Name -match 'RX|Pro|Vega 56|Vega 64') { 1 } else { 3 } } 'Intel' { if ($_.Name -match 'Arc') { 1 } else { 4 } } default { 2 } } } | Select-Object -First 1
    $layout = $null
    try { $layout = Get-PCOptiCpuLayout } catch { Write-Verbose 'no cpu layout' }
    $ramType = switch ([int]$(if ($mem) { $mem[0].SMBIOSMemoryType } else { 0 })) { 26 { 'DDR4' } 34 { 'DDR5' } 24 { 'DDR3' } default { '' } }
    $info = [pscustomobject]@{
        Detected = (Get-Date).ToString('s')
        Windows = $(if ($os) { $os.Caption -replace '^Microsoft ', '' } else { 'Windows' })
        Build = $(if ($os) { [int]$os.BuildNumber } else { 0 })
        Cpu = $(if ($cpu) { $cpu.Name.Trim() } else { '' })
        CpuVendor = $(if ($cpu.Name -match 'AMD|Ryzen') { 'AMD' } elseif ($cpu.Name -match 'Intel') { 'Intel' } else { 'Other' })
        Cores = [int]$cpu.NumberOfCores; Threads = [int]$cpu.NumberOfLogicalProcessors
        DualCcdX3D = [bool]($layout -and $layout.HasVCache)
        Gpus = $gpus
        PrimaryGpu = $(if ($primary) { $primary.Name } else { '' })
        PrimaryGpuVendor = $(if ($primary) { $primary.Vendor } else { 'Other' })
        RtxGeneration = $(if ($primary) { [int]$primary.RtxGeneration } else { 0 })
        GpuCount = $gpus.Count
        RamGB = [math]::Round((($mem | Measure-Object Capacity -Sum).Sum) / 1GB)
        RamType = $ramType
        IsLaptop = [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
        NvApi = (Test-PCOptiNvidia)
    }
    $script:SystemInfo = $info
    try { Write-PCOptiJson -Path (Get-PCOptiPath 'system-info.json') -InputObject $info } catch { Write-Verbose 'could not cache system info' }
    return $info
}

function New-PCOptiSupport {
    param([string]$Id, [string]$Feature, [ValidateSet('Supported', 'Limited', 'NotSupported')][string]$Status, [string]$Reason)
    [pscustomobject]@{ Id = $Id; Feature = $Feature; Status = $Status; Why = $Reason }
}

# Pure function of the system info, so it can be tested with made-up hardware.
function Get-PCOptiFeatureSupport {
    [CmdletBinding()]
    param($Info)
    if (-not $Info) { $Info = Get-PCOptiSystemInfo }
    $win11 = $Info.Build -ge 22000
    $nv = $Info.PrimaryGpuVendor -eq 'NVIDIA'
    $gen = [int]$Info.RtxGeneration

    if ($win11) { New-PCOptiSupport 'Windows11' 'Windows 11 tweaks (windowed-game optimizations, timer resolution)' 'Supported' "$($Info.Windows) build $($Info.Build)." }
    else { New-PCOptiSupport 'Windows11' 'Windows 11 tweaks (windowed-game optimizations, timer resolution)' 'NotSupported' "Needs Windows 11; this PC runs $($Info.Windows) build $($Info.Build)." }

    if ($win11) { New-PCOptiSupport 'Windows10Only' 'Stop Store apps running in the background' 'NotSupported' 'Windows 11 no longer has this global switch; set it per app in Settings > Apps.' }
    else { New-PCOptiSupport 'Windows10Only' 'Stop Store apps running in the background' 'Supported' 'Windows 10 supports this switch.' }

    if ($Info.Build -lt 19041) { New-PCOptiSupport 'GpuScheduling' 'Hardware-accelerated GPU scheduling' 'NotSupported' "Needs Windows 10 version 2004 (build 19041) or later; this PC has build $($Info.Build)." }
    elseif ($Info.PrimaryGpuVendor -in 'NVIDIA', 'AMD' -or $Info.PrimaryGpu -match 'Arc') { New-PCOptiSupport 'GpuScheduling' 'Hardware-accelerated GPU scheduling' 'Supported' "$($Info.PrimaryGpu) supports it with a current driver." }
    else { New-PCOptiSupport 'GpuScheduling' 'Hardware-accelerated GPU scheduling' 'NotSupported' "$($Info.PrimaryGpu) doesn't support it." }

    if ($nv -and $Info.NvApi) { New-PCOptiSupport 'NvidiaSettings' 'Per-game NVIDIA driver settings' 'Supported' "$($Info.PrimaryGpu) with NVIDIA driver." }
    elseif ($nv) { New-PCOptiSupport 'NvidiaSettings' 'Per-game NVIDIA driver settings' 'NotSupported' 'NVIDIA GPU found, but its driver API (nvapi64.dll) is missing. Reinstall the NVIDIA driver.' }
    else { New-PCOptiSupport 'NvidiaSettings' 'Per-game NVIDIA driver settings' 'NotSupported' "Needs an NVIDIA GPU; this PC has $($Info.PrimaryGpu)." }

    if ($gen -in 20, 30) { New-PCOptiSupport 'FrameGenMod' 'Frame generation mod (dlssg-to-fsr3)' 'Supported' "RTX $gen-series card: adds frame generation it doesn't have natively." }
    elseif ($gen -ge 40) { New-PCOptiSupport 'FrameGenMod' 'Frame generation mod (dlssg-to-fsr3)' 'NotSupported' "Your RTX $gen-series card already has DLSS Frame Generation built in, so the mod isn't needed." }
    else { New-PCOptiSupport 'FrameGenMod' 'Frame generation mod (dlssg-to-fsr3)' 'NotSupported' "Made for NVIDIA RTX 20/30 cards; this PC has $($Info.PrimaryGpu)." }

    if ($Info.DualCcdX3D) { New-PCOptiSupport 'CcdPinning' 'Ryzen X3D core pinning' 'Supported' "$($Info.Cpu) has a cache CCD and a frequency CCD." }
    elseif ($Info.CpuVendor -eq 'AMD') { New-PCOptiSupport 'CcdPinning' 'Ryzen X3D core pinning' 'NotSupported' "$($Info.Cpu) has one core group, so there is nothing to pin." }
    else { New-PCOptiSupport 'CcdPinning' 'Ryzen X3D core pinning' 'NotSupported' 'Only for AMD Ryzen 7900X3D/7950X3D/9900X3D/9950X3D-style CPUs.' }

    if ($Info.CpuVendor -eq 'AMD') { New-PCOptiSupport 'AmdTuning' 'AMD chipset checks and Ryzen BIOS guide' 'Supported' "$($Info.Cpu)." }
    else { New-PCOptiSupport 'AmdTuning' 'AMD chipset checks and Ryzen BIOS guide' 'NotSupported' 'Only for AMD Ryzen CPUs.' }

    if ($nv) { New-PCOptiSupport 'VideoCapture' 'Video benchmarking' 'Supported' 'Records on the GPU encoder (NVENC), costing only a few percent of FPS.' }
    else { New-PCOptiSupport 'VideoCapture' 'Video benchmarking' 'Limited' 'Works, but encodes on the CPU, which costs more FPS while recording.' }

    if ($Info.IsLaptop) { New-PCOptiSupport 'FanControl' 'Fan optimizer' 'Limited' "Most laptops don't let software control their fans; PC-Opti checks on first use." }
    else { New-PCOptiSupport 'FanControl' 'Fan optimizer' 'Supported' 'Most desktop motherboards are supported; PC-Opti checks on first use.' }

    if ($nv -and $gen -ge 20) { New-PCOptiSupport 'Upscalers' 'Upscaler updater' 'Supported' 'DLSS, FSR and XeSS updates all apply.' }
    else { New-PCOptiSupport 'Upscalers' 'Upscaler updater' 'Limited' 'DLSS files only matter on NVIDIA RTX cards; FSR and XeSS updates still apply.' }

    if ($Info.GpuCount -ge 2) { New-PCOptiSupport 'GpuPreference' 'High-performance GPU per game' 'Supported' "This PC has $($Info.GpuCount) GPUs." }
    else { New-PCOptiSupport 'GpuPreference' 'High-performance GPU per game' 'Limited' 'Only matters on PCs with two GPUs (like most gaming laptops); harmless here.' }

    if ($Info.IsLaptop) { New-PCOptiSupport 'PowerPlan' 'Performance power plan' 'Limited' 'Some laptops only allow the Balanced plan; best used while plugged in.' }
    else { New-PCOptiSupport 'PowerPlan' 'Performance power plan' 'Supported' 'Desktop PC.' }
}

function Get-PCOptiFeature {
    param([Parameter(Mandatory)][string]$Id)
    return (Get-PCOptiFeatureSupport | Where-Object { $_.Id -eq $Id } | Select-Object -First 1)
}

# $true unless the feature is NotSupported on this PC.
function Test-PCOptiFeature {
    param([Parameter(Mandatory)][string]$Id)
    $f = Get-PCOptiFeature -Id $Id
    return (-not $f -or $f.Status -ne 'NotSupported')
}

function Get-PCOptiHardwareSummary {
    param($Info)
    if (-not $Info) { $Info = Get-PCOptiSystemInfo }
    $parts = @($Info.Cpu, $Info.PrimaryGpu)
    if ($Info.RamGB) { $parts += ("{0} GB {1}" -f $Info.RamGB, $Info.RamType).Trim() }
    $parts += $Info.Windows
    return (($parts | Where-Object { $_ }) -join '  |  ')
}

function Get-PCOptiHardwareTable {
    param($Info)
    if (-not $Info) { $Info = Get-PCOptiSystemInfo }
    $rows = @(
        [pscustomobject]@{ Component = 'CPU'; Detected = "$($Info.Cpu) ($($Info.Cores) cores / $($Info.Threads) threads)$(if ($Info.DualCcdX3D) { ', dual-CCD X3D' })" }
    )
    foreach ($g in $Info.Gpus) { $rows += [pscustomobject]@{ Component = 'GPU'; Detected = "$($g.Name) (driver $($g.Driver))" } }
    $rows += [pscustomobject]@{ Component = 'Memory'; Detected = ("{0} GB {1}" -f $Info.RamGB, $Info.RamType).Trim() }
    $rows += [pscustomobject]@{ Component = 'Windows'; Detected = "$($Info.Windows) build $($Info.Build)" }
    $rows += [pscustomobject]@{ Component = 'Type'; Detected = $(if ($Info.IsLaptop) { 'Laptop' } else { 'Desktop' }) }
    return $rows
}
