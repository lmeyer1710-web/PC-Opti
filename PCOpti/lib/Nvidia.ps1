# Per-game NVIDIA driver settings through NVIDIA's own driver-settings API (NVAPI DRS),
# the same database the NVIDIA Control Panel's "Program Settings" uses.
# Settings: frame-rate cap, Low Latency Mode (On), and "Prefer maximum performance".
# Each original value is recorded; Undo puts back exactly what was there.

$script:NvSettingIds = @{
    FpsCap     = [uint32]0x10835002   # FRL_FPS_ID (0 = off, max 1023)
    LowLatency = [uint32]0x007BA09E   # PRERENDERLIMIT_ID (0 = app controlled, 1 = Low Latency "On")
    MaxPower   = [uint32]0x1057EB71   # PREFERRED_PSTATE_ID (1 = prefer maximum performance)
}

$script:NvSource = @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public sealed class PCOptiNvDrs : IDisposable {
    [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
    static extern IntPtr QueryInterface(uint id);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DInit();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DCreateSession(out IntPtr h);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DSession(IntPtr h);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DFindApp(IntPtr h, byte[] name, out IntPtr profile, byte[] app);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DFindProfile(IntPtr h, byte[] name, out IntPtr profile);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DCreateProfile(IntPtr h, byte[] info, out IntPtr profile);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DCreateApp(IntPtr h, IntPtr profile, byte[] app);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DGetSetting(IntPtr h, IntPtr profile, uint id, byte[] setting);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DSetSetting(IntPtr h, IntPtr profile, byte[] setting);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DDeleteSetting(IntPtr h, IntPtr profile, uint id);

    static T Fn<T>(uint id) where T : class {
        IntPtr p = QueryInterface(id);
        if (p == IntPtr.Zero) throw new InvalidOperationException("This NVIDIA driver does not offer function 0x" + id.ToString("X8") + ".");
        return Marshal.GetDelegateForFunctionPointer(p, typeof(T)) as T;
    }

    const int StringBytes = 4096;                 // NvAPI_UnicodeString = NvU16[2048]
    const int SettingSize = 12320;                // NVDRS_SETTING_V1
    const int ProfileSize = 4116;                 // NVDRS_PROFILE_V1
    const int AppSizeV1 = 12296;                  // NVDRS_APPLICATION_V1
    const int AppSizeV2 = 16392;                  // NVDRS_APPLICATION_V2
    const int AppSizeV3 = 16396;                  // NVDRS_APPLICATION_V3
    const int AppSizeV4 = 20492;                  // NVDRS_APPLICATION_V4

    IntPtr session;

    static void Check(int status, string what) {
        if (status != 0) throw new InvalidOperationException("NVIDIA driver settings: " + what + " failed (status " + status + ").");
    }

    static void PutString(byte[] buf, int offset, string s) {
        byte[] b = Encoding.Unicode.GetBytes(s.Length > 2047 ? s.Substring(0, 2047) : s);
        Array.Copy(b, 0, buf, offset, b.Length);
    }

    static byte[] Str(string s) { byte[] b = new byte[StringBytes]; PutString(b, 0, s); return b; }

    static void PutU32(byte[] buf, int offset, uint v) { Array.Copy(BitConverter.GetBytes(v), 0, buf, offset, 4); }

    public PCOptiNvDrs() {
        Check(Fn<DInit>(0x0150E828)(), "initialize");
        Check(Fn<DCreateSession>(0x0694D52E)(out session), "open session");
        Check(Fn<DSession>(0x375DBD6B)(session), "load settings");
    }

    // Profile that applies to exeName; creates "PC-Opti: exe" when none exists.
    public IntPtr ProfileForExe(string exeName, out bool created) { return ProfileForExe(exeName, true, out created); }

    // Profile for exeName; IntPtr.Zero when none exists and allowCreate is false.
    public IntPtr ProfileForExe(string exeName, bool allowCreate, out bool created) {
        created = false;
        IntPtr profile;
        var find = Fn<DFindApp>(0xEEE566B2);
        int[] sizes = new[] { AppSizeV1, AppSizeV2, AppSizeV3, AppSizeV4 };
        for (int v = 0; v < sizes.Length; v++) {
            byte[] app = new byte[sizes[v]];
            PutU32(app, 0, (uint)sizes[v] | ((uint)(v + 1) << 16));
            int st = find(session, Str(exeName), out profile, app);
            if (st == 0) return profile;
            if (st != -9) break;                  // -9 = incompatible struct version: try the next one
        }
        string name = "PC-Opti: " + exeName;
        if (Fn<DFindProfile>(0x7E4A9A0B)(session, Str(name), out profile) == 0) return profile;
        if (!allowCreate) return IntPtr.Zero;
        {
            byte[] info = new byte[ProfileSize];
            PutU32(info, 0, (uint)ProfileSize | (1u << 16));
            PutString(info, 4, name);
            PutU32(info, 4100, 1);                // gpuSupport: GeForce
            Check(Fn<DCreateProfile>(0xCC176068)(session, info, out profile), "create profile");
            byte[] app = new byte[AppSizeV1];
            PutU32(app, 0, (uint)AppSizeV1 | (1u << 16));
            PutString(app, 8, exeName.ToLowerInvariant());
            PutString(app, 4104, exeName);
            Check(Fn<DCreateApp>(0x4347A9DE)(session, profile, app), "add program to profile");
            created = true;
        }
        return profile;
    }

    // Returns the value set directly in this profile, or -1 if it is inherited/default.
    public long GetOwnValue(IntPtr profile, uint id) {
        byte[] s = new byte[SettingSize];
        PutU32(s, 0, (uint)SettingSize | (1u << 16));
        if (Fn<DGetSetting>(0x73BF8338)(session, profile, id, s) != 0) return -1;
        int location = BitConverter.ToInt32(s, 4108);  // 0 = this profile
        if (location != 0) return -1;
        if (BitConverter.ToUInt32(s, 4112) == 1) return -1;   // NVIDIA's built-in value: Reset restores it
        return BitConverter.ToUInt32(s, 8220);         // u32CurrentValue
    }

    public void Set(IntPtr profile, uint id, uint value) {
        byte[] s = new byte[SettingSize];
        PutU32(s, 0, (uint)SettingSize | (1u << 16));
        PutU32(s, 4100, id);
        PutU32(s, 4104, 0);                       // NVDRS_DWORD_TYPE
        PutU32(s, 8220, value);
        Check(Fn<DSetSetting>(0x577DD202)(session, profile, s), "set setting 0x" + id.ToString("X8"));
    }

    public void Reset(IntPtr profile, uint id) {
        Fn<DDeleteSetting>(0xE4A26362)(session, profile, id);   // not-found is fine
    }

    public void Save() { Check(Fn<DSession>(0xFCBC7E14)(session), "save settings"); }

    public void Dispose() {
        if (session != IntPtr.Zero) { try { Fn<DSession>(0xDAD9CFF8)(session); } catch { } session = IntPtr.Zero; }
    }
}
'@

function Test-PCOptiNvidia {
    if (-not (Test-PCOptiWindows)) { return $false }
    if (-not [Environment]::Is64BitProcess) { return $false }   # nvapi64.dll needs 64-bit PowerShell
    if (-not (Test-Path (Join-Path $env:windir 'System32\nvapi64.dll'))) { return $false }
    return [bool](Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'NVIDIA|GeForce|RTX|GTX' })
}

function Open-PCOptiNvidiaSession {
    if (-not (Test-PCOptiNvidia)) { throw 'No NVIDIA GPU/driver found.' }
    if (-not ('PCOptiNvDrs' -as [type])) { Add-Type -TypeDefinition $script:NvSource }
    return New-Object PCOptiNvDrs
}

# Pure function: which NVIDIA settings a profile asks for (setting name -> value, $null = default).
function Get-PCOptiNvidiaWanted {
    param([int]$FpsCap = 0, [bool]$LowLatency = $false, [bool]$MaxPower = $false)
    $w = [ordered]@{}
    $w['FpsCap'] = $(if ($FpsCap -gt 0) { [uint32][math]::Min(1023, $FpsCap) } else { $null })
    $w['LowLatency'] = $(if ($LowLatency) { [uint32]1 } else { $null })
    $w['MaxPower'] = $(if ($MaxPower) { [uint32]1 } else { $null })
    return $w
}

function Set-PCOptiNvidiaGameSetting {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ExeName, [int]$FpsCap = 0, [bool]$LowLatency = $false, [bool]$MaxPower = $false)
    $exe = if ($ExeName -match '\.exe$') { $ExeName } else { "$ExeName.exe" }
    $wanted = Get-PCOptiNvidiaWanted -FpsCap $FpsCap -LowLatency $LowLatency -MaxPower $MaxPower
    $stateFile = Get-PCOptiPath 'nvidia-state.json'
    $state = @(@(Read-PCOptiJson -Path $stateFile -Default @()) | Where-Object { $_ })
    $nv = Open-PCOptiNvidiaSession
    try {
        $created = $false
        $nvProfile = $nv.ProfileForExe($exe, [ref]$created)
        foreach ($name in $wanted.Keys) {
            $id = $script:NvSettingIds[$name]
            if (-not ($state | Where-Object { $_.Exe -eq $exe -and $_.Setting -eq $name })) {
                $state += [pscustomobject]@{ Exe = $exe; Setting = $name; Original = $nv.GetOwnValue($nvProfile, $id) }
            }
            if ($null -ne $wanted[$name]) { $nv.Set($nvProfile, $id, [uint32]$wanted[$name]) }
            else {
                $orig = ($state | Where-Object { $_.Exe -eq $exe -and $_.Setting -eq $name } | Select-Object -First 1).Original
                if ([long]$orig -ge 0) { $nv.Set($nvProfile, $id, [uint32]$orig) } else { $nv.Reset($nvProfile, $id) }
            }
        }
        $nv.Save()
    }
    finally { $nv.Dispose() }
    Write-PCOptiJson -Path $stateFile -InputObject @($state)
    Write-PCOptiLog "NVIDIA settings for ${exe}: cap=$FpsCap lowlatency=$LowLatency maxpower=$MaxPower"
}

function Undo-PCOptiNvidiaGameSetting {
    param([Parameter(Mandatory)][string]$ExeName)
    $exe = if ($ExeName -match '\.exe$') { $ExeName } else { "$ExeName.exe" }
    $stateFile = Get-PCOptiPath 'nvidia-state.json'
    $state = @(@(Read-PCOptiJson -Path $stateFile -Default @()) | Where-Object { $_ })
    $mine = @($state | Where-Object { $_.Exe -eq $exe })
    if (-not $mine) { return }
    $nv = Open-PCOptiNvidiaSession
    try {
        $created = $false
        $nvProfile = $nv.ProfileForExe($exe, $false, [ref]$created)
        if ($nvProfile -eq [IntPtr]::Zero) { $mine = @() }   # profile is gone: nothing left to restore
        foreach ($m in $mine) {
            $id = $script:NvSettingIds[$m.Setting]
            if ([long]$m.Original -ge 0) { $nv.Set($nvProfile, $id, [uint32]$m.Original) } else { $nv.Reset($nvProfile, $id) }
        }
        $nv.Save()
    }
    finally { $nv.Dispose() }
    Write-PCOptiJson -Path $stateFile -InputObject @($state | Where-Object { $_.Exe -ne $exe })
    Write-PCOptiLog "NVIDIA settings for $exe restored"
}
