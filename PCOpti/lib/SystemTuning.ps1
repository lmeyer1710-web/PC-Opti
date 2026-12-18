# CPU core groups (Ryzen X3D), AMD platform checks, timer resolution and interrupt (MSI) checks.

$script:SystemSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class PCOptiSystem {
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetLogicalProcessorInformationEx(int relationship, IntPtr buffer, ref uint length);

    [DllImport("ntdll.dll")]
    static extern int NtQueryTimerResolution(out uint minimum, out uint maximum, out uint current);

    public class L3Cache { public long SizeBytes; public ulong Mask; public int Group; }

    // One entry per L3 cache (on Ryzen: one per CCD).
    public static List<L3Cache> GetL3Caches() {
        var list = new List<L3Cache>();
        uint len = 0;
        GetLogicalProcessorInformationEx(2, IntPtr.Zero, ref len);   // RelationCache
        if (len == 0) return list;
        IntPtr buf = Marshal.AllocHGlobal((int)len);
        try {
            if (!GetLogicalProcessorInformationEx(2, buf, ref len)) return list;
            int offset = 0;
            while (offset < len) {
                IntPtr p = new IntPtr(buf.ToInt64() + offset);
                int relationship = Marshal.ReadInt32(p, 0);
                int size = Marshal.ReadInt32(p, 4);
                if (relationship == 2 && Marshal.ReadByte(p, 8) == 3) {
                    list.Add(new L3Cache {
                        SizeBytes = (uint)Marshal.ReadInt32(p, 12),
                        Mask = (ulong)Marshal.ReadInt64(p, 40),
                        Group = Marshal.ReadInt16(p, 48)
                    });
                }
                if (size <= 0) break;
                offset += size;
            }
        } finally { Marshal.FreeHGlobal(buf); }
        return list;
    }

    // Timer resolution in 100 ns units: minimum (coarsest), maximum (finest), current.
    public static uint[] TimerResolution() {
        uint min, max, cur;
        NtQueryTimerResolution(out min, out max, out cur);
        return new uint[] { min, max, cur };
    }
}
'@

function Initialize-PCOptiSystemType {
    if (-not ('PCOptiSystem' -as [type])) { Add-Type -TypeDefinition $script:SystemSource }
}

# Pure function: picks the cache (big L3) and frequency (small L3) core groups.
function Get-PCOptiCcdLayout {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$L3)
    $g0 = @($L3 | Where-Object { [int]$_.Group -eq 0 })
    if ($g0.Count -lt 2) { return [pscustomobject]@{ DualCcd = $false; HasVCache = $false; CacheMask = 0; FrequencyMask = 0 } }
    $sorted = @($g0 | Sort-Object { [long]$_.SizeBytes } -Descending)
    $big = $sorted[0]; $small = $sorted[-1]
    [pscustomobject]@{
        DualCcd = $true
        HasVCache = ([long]$big.SizeBytes -gt [long]$small.SizeBytes)
        CacheMask = [uint64]$big.Mask
        FrequencyMask = [uint64]$small.Mask
        CacheMB = [math]::Round([long]$big.SizeBytes / 1MB)
        FrequencyMB = [math]::Round([long]$small.SizeBytes / 1MB)
    }
}

function Get-PCOptiCpuLayout {
    if (-not [Environment]::Is64BitProcess) { throw 'Needs 64-bit PowerShell.' }
    Initialize-PCOptiSystemType
    $l3 = @([PCOptiSystem]::GetL3Caches() | ForEach-Object { [pscustomobject]@{ SizeBytes = $_.SizeBytes; Mask = $_.Mask; Group = $_.Group } })
    $layout = Get-PCOptiCcdLayout -L3 $l3
    $layout | Add-Member -Force Cpu ((Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim())
    return $layout
}

# Mask for a profile's CpuAffinity setting, or 0 for "leave it to Windows".
function Get-PCOptiAffinityMask {
    param([string]$Choice)
    if (-not $Choice -or $Choice -eq 'Default') { return [uint64]0 }
    $l = Get-PCOptiCpuLayout
    if (-not $l.HasVCache) { return [uint64]0 }
    if ($Choice -eq 'CacheCcd') { return [uint64]$l.CacheMask }
    if ($Choice -eq 'FrequencyCcd') { return [uint64]$l.FrequencyMask }
    return [uint64]0
}

function Test-PCOptiInstalledProgram {
    param([Parameter(Mandatory)][string]$Pattern)
    foreach ($root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
        if (Get-ChildItem $root -ErrorAction SilentlyContinue | Get-ItemProperty -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match $Pattern }) { return $true }
    }
    return $false
}

function Test-PCOptiAmdPlatform {
    $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
    if ($cpu -notmatch 'AMD|Ryzen') { return }
    if (Test-PCOptiInstalledProgram -Pattern 'AMD Chipset Software') { New-PCOptiFinding 'CPU' 'AMD chipset driver' 'OK' 'Installed.' }
    else {
        New-PCOptiFinding 'CPU' 'AMD chipset driver' 'Warn' "AMD's chipset driver isn't installed. Ryzen needs it for correct power management and core scheduling." 'Download "AMD Chipset Drivers" for your motherboard chipset from amd.com/support and install it.'
    }
    $layout = $null
    try { $layout = Get-PCOptiCpuLayout } catch { Write-Verbose 'layout unavailable' }
    if ($layout -and $layout.HasVCache) {
        $svc = Get-Service -Name 'amd3dvcache' -ErrorAction SilentlyContinue
        if ($svc) {
            New-PCOptiFinding 'CPU' 'X3D core scheduling' 'OK' "Dual-CCD X3D CPU ($($layout.CacheMB) MB cache CCD + $($layout.FrequencyMB) MB frequency CCD); AMD's 3D V-Cache optimizer is installed." `
                'Keep Game Mode on. If a game still stutters, set its profile to "Cache CCD" and A/B test it.'
        }
        else {
            New-PCOptiFinding 'CPU' 'X3D core scheduling' 'Warn' "Dual-CCD X3D CPU, but AMD's 3D V-Cache Performance Optimizer driver isn't running, so games may land on the slower cores." `
                'Install the latest AMD chipset driver and keep Game Mode on. You can also pin games to the cache CCD in their game profile.'
        }
    }
    New-PCOptiFinding 'CPU' 'Ryzen BIOS tuning' 'Info' 'Precision Boost Overdrive (PBO) and Curve Optimizer can add a few percent of CPU performance and lower temperatures. EXPO makes RAM run at its rated speed.' `
        'In BIOS: 1) turn on EXPO; 2) PBO > Curve Optimizer > All Cores > Negative, start at 10; 3) test stability with Cinebench and OCCT for an hour; 4) if it crashes, lower the value by 5. Skip this if you are not comfortable in the BIOS.'
}

function Get-PCOptiTimerResolution {
    Initialize-PCOptiSystemType
    $r = [PCOptiSystem]::TimerResolution()
    [pscustomobject]@{ CoarsestMs = $r[0] / 10000.0; FinestMs = $r[1] / 10000.0; CurrentMs = $r[2] / 10000.0 }
}

function Test-PCOptiTimer {
    $t = Get-PCOptiTimerResolution
    $global = Get-PCOptiRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel' -Name 'GlobalTimerResolutionRequests'
    $build = [int](Get-CimInstance Win32_OperatingSystem).BuildNumber
    $detail = 'Current timer resolution {0:N2} ms (finest {1:N2} ms).' -f $t.CurrentMs, $t.FinestMs
    if ($build -ge 22000 -and -not ($global -and [int]$global.Value -eq 1)) {
        New-PCOptiFinding 'Windows' 'Timer resolution' 'Info' "$detail On Windows 11, a game's timer requests can be ignored when its window isn't in focus or is covered." 'Optional: try the "Global timer resolution requests" tweak and A/B test it. Many PCs see no difference.'
    }
    else { New-PCOptiFinding 'Windows' 'Timer resolution' 'OK' $detail }
}

# Message Signaled Interrupts for the GPU and network cards. Report only.
function Test-PCOptiMsiMode {
    $devices = @(Get-PnpDevice -Class Display, Net -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^PCI\\' -and $_.Status -eq 'OK' })
    foreach ($d in $devices) {
        $key = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
        $v = Get-PCOptiRegValue -Path $key -Name 'MSISupported'
        if ($v -and [int]$v.Value -eq 1) { New-PCOptiFinding 'Drivers' "Interrupts: $($d.FriendlyName)" 'OK' 'Uses Message Signaled Interrupts (MSI), the modern low-latency mode.' }
        else {
            New-PCOptiFinding 'Drivers' "Interrupts: $($d.FriendlyName)" 'Info' 'Uses line-based interrupts. MSI mode can reduce latency on some devices, but forcing it on hardware that does not handle it well causes crashes.' `
                'PC-Opti only reports this. Updating the driver is the safe fix; change it manually only if you know the device supports MSI.'
        }
    }
}
