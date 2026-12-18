# Per-game profiles, a background watcher that applies them while a game runs,
# and ProBalance-style calming of background apps that hog the CPU.

$script:WatcherTaskName = 'PCOpti Game Watcher'
$script:ProtectedProcesses = @(
    'System', 'Idle', 'Registry', 'Memory Compression', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass',
    'svchost', 'dwm', 'explorer', 'audiodg', 'fontdrvhost', 'MsMpEng', 'NisSrv', 'SecurityHealthService',
    'powershell', 'pwsh', 'conhost', 'WindowsTerminal', 'taskmgr', 'ctfmon', 'sihost', 'RuntimeBroker', 'StartMenuExperienceHost', 'ShellExperienceHost'
)
# Apps that should never be slowed down while gaming (voice chat, streaming).
$script:DefaultCalmExclusions = @('obs64', 'obs32', 'Discord', 'vesktop', 'TeamSpeak', 'ts3client_win64', 'Mumble', 'nvcontainer', 'NVIDIA Overlay', 'RadeonSoftware', 'steam', 'steamwebhelper', 'EpicGamesLauncher')

$script:ForegroundSource = @'
using System;
using System.Runtime.InteropServices;
public static class PCOptiForeground {
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    public static int ProcessId() { uint pid; GetWindowThreadProcessId(GetForegroundWindow(), out pid); return (int)pid; }
}
'@

function Get-PCOptiForegroundPid {
    if (-not ('PCOptiForeground' -as [type])) { Add-Type -TypeDefinition $script:ForegroundSource }
    return [PCOptiForeground]::ProcessId()
}

# ---------- settings ----------

function Get-PCOptiSetting {
    $s = Read-PCOptiJson -Path (Get-PCOptiPath 'settings.json') -Default $null
    if (-not $s) { $s = [pscustomobject]@{} }
    $defaults = [ordered]@{
        CalmExclusions = $script:DefaultCalmExclusions
        CalmThresholdPercent = 10
        WatcherIntervalSeconds = 3
        ClaudeModel = 'claude-sonnet-5-5'
        GitHubRepo = 'lmeyer1710-web/PC-Opti'
    }
    foreach ($k in $defaults.Keys) { if (-not ($s.PSObject.Properties.Name -contains $k)) { $s | Add-Member $k $defaults[$k] } }
    return $s
}

function Set-PCOptiSetting {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)]$Value)
    $s = Get-PCOptiSetting
    $s.$Name = $Value
    Write-PCOptiJson -Path (Get-PCOptiPath 'settings.json') -InputObject $s
}

# ---------- profiles ----------

function Get-PCOptiProfile {
    param([string]$Name)
    $list = @(@(Read-PCOptiJson -Path (Get-PCOptiPath 'profiles.json') -Default @()) | Where-Object { $_ })
    if ($Name) { return @($list | Where-Object { $_.Name -eq $Name }) }
    return @($list)
}

function Set-PCOptiProfile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$ProcessName,
        [string]$ExePath = '',
        [ValidateSet('Normal', 'AboveNormal', 'High')][string]$Priority = 'AboveNormal',
        [bool]$HighPerformanceGpu = $true,
        [bool]$PowerPlanBoost = $true,
        [bool]$CalmBackground = $true,
        [string[]]$CloseApps = @(),
        [bool]$RestartClosedApps = $true,
        [ValidateSet('Default', 'CacheCcd', 'FrequencyCcd')][string]$CpuAffinity = 'Default',
        [int]$NvFpsCap = 0,
        [bool]$NvLowLatency = $false,
        [bool]$NvMaxPower = $false
    )
    $proc = ($ProcessName -replace '\.exe$', '').Trim()
    $close = @($CloseApps | ForEach-Object { ($_ -replace '\.exe$', '').Trim() } | Where-Object { $_ })
    $bad = @($close | Where-Object { $script:ProtectedProcesses -contains $_ })
    if ($bad) { throw "These are part of Windows and can't be closed: $($bad -join ', ')" }
    if ($close -contains $proc) { throw "A game profile can't close the game itself." }

    $entry = [pscustomobject]@{
        Name = $Name; ProcessName = $proc; ExePath = $ExePath; Priority = $Priority
        HighPerformanceGpu = $HighPerformanceGpu; PowerPlanBoost = $PowerPlanBoost; CalmBackground = $CalmBackground
        CloseApps = $close; RestartClosedApps = $RestartClosedApps
        CpuAffinity = $CpuAffinity; NvFpsCap = $NvFpsCap; NvLowLatency = $NvLowLatency; NvMaxPower = $NvMaxPower
    }
    $list = @(Get-PCOptiProfile | Where-Object { $_.Name -ne $Name }) + $entry
    Write-PCOptiJson -Path (Get-PCOptiPath 'profiles.json') -InputObject @($list | Sort-Object Name)
    if ($ExePath -and (Test-PCOptiWindows)) { Set-PCOptiGpuPreference -ExePath $ExePath -HighPerformance $HighPerformanceGpu }
    $nvWanted = ($NvFpsCap -gt 0) -or $NvLowLatency -or $NvMaxPower
    $nvBefore = @(@(Read-PCOptiJson -Path (Get-PCOptiPath 'nvidia-state.json') -Default @()) | Where-Object { $_ -and $_.Exe -eq "$proc.exe" })
    if (($nvWanted -or $nvBefore) -and (Test-PCOptiNvidia)) {
        try { Set-PCOptiNvidiaGameSetting -ExeName $proc -FpsCap $NvFpsCap -LowLatency $NvLowLatency -MaxPower $NvMaxPower }
        catch { Write-PCOptiLog "NVIDIA settings for $proc failed: $($_.Exception.Message)" -File 'errors.log'; throw "Profile saved, but the NVIDIA settings could not be applied: $($_.Exception.Message)" }
    }
    Write-PCOptiLog "profile saved: $Name ($proc)"
    return $entry
}

function Remove-PCOptiProfile {
    param([Parameter(Mandatory)][string]$Name)
    $p = Get-PCOptiProfile -Name $Name | Select-Object -First 1
    if (-not $p) { return }
    if ($p.ExePath -and (Test-PCOptiWindows)) { Set-PCOptiGpuPreference -ExePath $p.ExePath -HighPerformance $false }
    if (Test-PCOptiNvidia) { try { Undo-PCOptiNvidiaGameSetting -ExeName $p.ProcessName } catch { Write-PCOptiLog "NVIDIA restore failed: $($_.Exception.Message)" -File 'errors.log' } }
    $list = @(Get-PCOptiProfile | Where-Object { $_.Name -ne $Name })
    Write-PCOptiJson -Path (Get-PCOptiPath 'profiles.json') -InputObject $list
    Write-PCOptiLog "profile removed: $Name"
}

# Windows Settings > Graphics > per-app "High performance" GPU. Restores the
# original choice when turned off.
function Set-PCOptiGpuPreference {
    param([Parameter(Mandatory)][string]$ExePath, [Parameter(Mandatory)][bool]$HighPerformance)
    $state = Read-PCOptiState -File 'profile-state.json'
    if ($HighPerformance) {
        Backup-PCOptiRegValue -State $state -Path $script:DxPrefs -Name $ExePath
        $cur = Get-PCOptiRegValue -Path $script:DxPrefs -Name $ExePath
        $new = Set-PCOptiSettingString -Text $(if ($cur) { [string]$cur.Value } else { '' }) -Key 'GpuPreference' -Value '2'
        Set-PCOptiRegValue -Path $script:DxPrefs -Name $ExePath -Value $new -Type 'String'
    }
    else {
        $entry = $state.Registry | Where-Object { $_.Key -eq "$script:DxPrefs|$ExePath" } | Select-Object -First 1
        if ($entry) { Restore-PCOptiRegValue -Entry $entry; $state.Registry = @($state.Registry | Where-Object { $_.Key -ne $entry.Key }) }
    }
    Save-PCOptiState -State $state -File 'profile-state.json'
}

# ---------- game sessions ----------

function Start-PCOptiGameSession {
    param([Parameter(Mandatory)]$GameProfile, [Parameter(Mandatory)][System.Diagnostics.Process]$Process)
    $session = @{
        Profile = $GameProfile; Pid = $Process.Id; Started = Get-Date
        PowerScheme = $null; Closed = @(); Restrained = @{}; CpuSnapshot = @{}; LastSample = $null; Log = @()
    }
    $say = { param($m) $session.Log += $m; Write-PCOptiLog "[$($GameProfile.Name)] $m" -File 'watcher.log' }

    if ($GameProfile.Priority -and $GameProfile.Priority -ne 'Normal') {
        try { $Process.PriorityClass = $GameProfile.Priority; & $say "priority $($GameProfile.Priority)" }
        catch { & $say "couldn't set priority (anti-cheat may block it): $($_.Exception.Message)" }
    }
    if ($GameProfile.PSObject.Properties.Name -contains 'CpuAffinity' -and $GameProfile.CpuAffinity -and $GameProfile.CpuAffinity -ne 'Default') {
        try {
            $mask = Get-PCOptiAffinityMask -Choice $GameProfile.CpuAffinity
            if ($mask -gt 0) { $Process.ProcessorAffinity = [IntPtr][int64]$mask; & $say "pinned to $($GameProfile.CpuAffinity)" }
            else { & $say 'CPU pinning skipped: this CPU has no separate cache/frequency core groups' }
        }
        catch { & $say "couldn't pin CPU cores: $($_.Exception.Message)" }
    }
    if ($GameProfile.PowerPlanBoost -and -not (Test-PCOptiPerformancePlanActive)) {
        try { $a = Get-PCOptiActiveScheme; $session.PowerScheme = $a.Guid; $null = Enable-PCOptiPerformancePlan; & $say 'performance power plan on' }
        catch { & $say "power plan: $($_.Exception.Message)" }
    }
    foreach ($name in @($GameProfile.CloseApps)) {
        foreach ($p in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
            $path = $null
            try { $path = $p.Path } catch { Write-Verbose 'no path' }
            if ($path -and -not ($session.Closed | Where-Object { $_.Path -eq $path })) { $session.Closed += [pscustomobject]@{ Name = $p.ProcessName; Path = $path } }
            try { $null = $p.CloseMainWindow() } catch { Write-Verbose 'no window' }
        }
    }
    if ($GameProfile.CloseApps) {
        Start-Sleep -Seconds 5
        foreach ($name in @($GameProfile.CloseApps)) {
            foreach ($p in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) { try { $p.Kill() } catch { Write-Verbose "couldn't stop $name" } }
        }
        if ($session.Closed) { & $say ('closed ' + (($session.Closed | ForEach-Object Name) -join ', ')) }
    }
    return $session
}

# Lowers background processes that hog the CPU to BelowNormal; restores them
# once they go quiet. Call repeatedly (the watcher does, every few seconds).
function Invoke-PCOptiBackgroundCalm {
    param([Parameter(Mandatory)][hashtable]$Session, [double]$ThresholdPercent = 10, [string[]]$Exclusions = @())
    $now = Get-Date
    $cores = [Environment]::ProcessorCount
    $fg = 0
    try { $fg = Get-PCOptiForegroundPid } catch { Write-Verbose 'no foreground' }
    $skip = $script:ProtectedProcesses + $Exclusions
    $newSnap = @{}
    foreach ($p in (Get-Process)) {
        $cpu = $null
        try { $cpu = $p.TotalProcessorTime.TotalSeconds } catch { continue }   # no access (elevated/system process)
        $newSnap[$p.Id] = $cpu
        if (-not $Session.LastSample -or -not $Session.CpuSnapshot.ContainsKey($p.Id)) { continue }
        if ($p.Id -eq $Session.Pid -or $p.Id -eq $fg -or $p.Id -eq $PID -or $skip -contains $p.ProcessName) { continue }
        $elapsed = ($now - $Session.LastSample).TotalSeconds
        if ($elapsed -le 0) { continue }
        $pct = 100 * ($cpu - $Session.CpuSnapshot[$p.Id]) / ($elapsed * $cores)
        $key = [string]$p.Id
        if ($Session.Restrained.ContainsKey($key)) {
            $r = $Session.Restrained[$key]
            if ($pct -lt ($ThresholdPercent / 4)) { $r.Quiet++ } else { $r.Quiet = 0 }
            if ($r.Quiet -ge 3) {
                try { $p.PriorityClass = $r.Original } catch { Write-Verbose 'restore failed' }
                $Session.Restrained.Remove($key)
            }
        }
        elseif ($pct -ge $ThresholdPercent) {
            try {
                $orig = $p.PriorityClass
                if ($orig -in @('Normal', 'AboveNormal')) {
                    $p.PriorityClass = 'BelowNormal'
                    $Session.Restrained[$key] = @{ Name = $p.ProcessName; Original = [string]$orig; Quiet = 0; Process = $p }
                    Write-PCOptiLog ("[{0}] calmed {1} ({2:N0}% CPU)" -f $Session.Profile.Name, $p.ProcessName, $pct) -File 'watcher.log'
                }
            }
            catch { Write-Verbose "couldn't lower $($p.ProcessName)" }
        }
    }
    $Session.CpuSnapshot = $newSnap
    $Session.LastSample = $now
}

function Stop-PCOptiGameSession {
    param([Parameter(Mandatory)][hashtable]$Session)
    foreach ($r in @($Session.Restrained.Values)) {
        try { if (-not $r.Process.HasExited) { $r.Process.PriorityClass = $r.Original } } catch { Write-Verbose 'restore failed' }
    }
    $Session.Restrained.Clear()
    if ($Session.PowerScheme) { powercfg /setactive $Session.PowerScheme | Out-Null }
    if ($Session.Profile.RestartClosedApps) {
        foreach ($c in $Session.Closed) {
            if (Get-Process -Name $c.Name -ErrorAction SilentlyContinue) { continue }
            # Started through Explorer so the app never inherits admin rights from us.
            try { Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$($c.Path)`"" } catch { Write-Verbose "couldn't restart $($c.Name)" }
        }
    }
    $mins = [math]::Round(((Get-Date) - $Session.Started).TotalMinutes)
    Write-PCOptiLog "[$($Session.Profile.Name)] session ended after $mins min; everything restored" -File 'watcher.log'
}

# ---------- watcher ----------

function Start-PCOptiWatcher {
    [CmdletBinding()]
    param([int]$IntervalSeconds = 0)
    $settings = Get-PCOptiSetting
    if ($IntervalSeconds -le 0) { $IntervalSeconds = [int]$settings.WatcherIntervalSeconds }
    $profilesFile = Get-PCOptiPath 'profiles.json'
    $profiles = @(Get-PCOptiProfile); $stamp = $null
    $sessions = @{}
    Write-PCOptiLog "watcher started (pid $PID)" -File 'watcher.log'
    try {
        while ($true) {
            if (Test-Path $profilesFile) {
                $t = (Get-Item $profilesFile).LastWriteTimeUtc
                if ($t -ne $stamp) { $profiles = @(Get-PCOptiProfile); $settings = Get-PCOptiSetting; $stamp = $t }
            }
            foreach ($p in $profiles) {
                $proc = Get-Process -Name $p.ProcessName -ErrorAction SilentlyContinue | Select-Object -First 1
                $active = $sessions.ContainsKey($p.Name)
                if ($proc -and -not $active) {
                    Start-Sleep -Seconds 5   # let the game finish starting
                    $proc = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
                    if ($proc) { $sessions[$p.Name] = Start-PCOptiGameSession -GameProfile $p -Process $proc }
                }
                elseif ($active -and (-not $proc -or $proc.Id -ne $sessions[$p.Name].Pid)) {
                    Stop-PCOptiGameSession -Session $sessions[$p.Name]
                    $sessions.Remove($p.Name)
                }
                elseif ($active -and $p.CalmBackground) {
                    Invoke-PCOptiBackgroundCalm -Session $sessions[$p.Name] -ThresholdPercent $settings.CalmThresholdPercent -Exclusions @($settings.CalmExclusions)
                }
            }
            $status = [pscustomobject]@{
                Pid = $PID; Updated = (Get-Date).ToString('s')
                Active = @($sessions.Keys)
                Calmed = @($sessions.Values | ForEach-Object { $_.Restrained.Values | ForEach-Object { $_.Name } })
            }
            Write-PCOptiJson -Path (Get-PCOptiPath 'watcher-status.json') -InputObject $status
            Start-Sleep -Seconds $IntervalSeconds
        }
    }
    finally {
        foreach ($s in @($sessions.Values)) { Stop-PCOptiGameSession -Session $s }
        Write-PCOptiLog 'watcher stopped' -File 'watcher.log'
    }
}

function Get-PCOptiWatcherStatus {
    $task = Get-ScheduledTask -TaskName $script:WatcherTaskName -ErrorAction SilentlyContinue
    $st = Read-PCOptiJson -Path (Get-PCOptiPath 'watcher-status.json') -Default $null
    $running = $false
    if ($st -and $st.Pid) { $running = [bool](Get-Process -Id $st.Pid -ErrorAction SilentlyContinue) -and ((Get-Date) - [datetime]$st.Updated).TotalSeconds -lt 60 }
    [pscustomobject]@{
        Installed = [bool]$task
        Running = $running
        ActiveGames = $(if ($running) { @($st.Active) -join ', ' } else { '' })
        Calmed = $(if ($running) { @($st.Calmed) -join ', ' } else { '' })
    }
}

# Runs the watcher at sign-in, hidden, with normal (not admin) rights.
function Install-PCOptiWatcher {
    param([Parameter(Mandatory)][string]$EntryScript)
    $user = "$env:USERDOMAIN\$env:USERNAME"
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$EntryScript`" -Watch"
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $script:WatcherTaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
    Start-ScheduledTask -TaskName $script:WatcherTaskName
    Write-PCOptiLog 'watcher installed'
}

function Uninstall-PCOptiWatcher {
    Stop-ScheduledTask -TaskName $script:WatcherTaskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $script:WatcherTaskName -Confirm:$false -ErrorAction SilentlyContinue
    $st = Read-PCOptiJson -Path (Get-PCOptiPath 'watcher-status.json') -Default $null
    if ($st -and $st.Pid) { Stop-Process -Id $st.Pid -ErrorAction SilentlyContinue }
    Write-PCOptiLog 'watcher removed'
}

# ---------- export / import ----------

function Export-PCOptiConfig {
    param([Parameter(Mandatory)][string]$Path)
    $cfg = [pscustomobject]@{
        Version = 1
        Tweaks = @(Get-PCOptiTweakStatus | Where-Object Active | ForEach-Object Id)
        Profiles = @(Get-PCOptiProfile)
        Settings = (Get-PCOptiSetting)
    }
    Write-PCOptiJson -Path $Path -InputObject $cfg
    return $Path
}

function Import-PCOptiConfig {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [switch]$ApplyTweaks)
    $cfg = Get-Content $Path -Raw | ConvertFrom-Json
    foreach ($p in @($cfg.Profiles)) {
        if (-not $p) { continue }
        $exe = $p.ExePath
        if ($exe -and -not (Test-Path $exe)) { $exe = '' }   # path from another PC
        $null = Set-PCOptiProfile -Name $p.Name -ProcessName $p.ProcessName -ExePath $exe -Priority $p.Priority `
            -HighPerformanceGpu ([bool]$p.HighPerformanceGpu) -PowerPlanBoost ([bool]$p.PowerPlanBoost) -CalmBackground ([bool]$p.CalmBackground) `
            -CloseApps @($p.CloseApps) -RestartClosedApps ([bool]$p.RestartClosedApps) `
            -CpuAffinity $(if ($p.CpuAffinity) { $p.CpuAffinity } else { 'Default' }) -NvFpsCap ([int]$p.NvFpsCap) -NvLowLatency ([bool]$p.NvLowLatency) -NvMaxPower ([bool]$p.NvMaxPower)
    }
    if ($cfg.Settings) {
        foreach ($prop in $cfg.Settings.PSObject.Properties) { Set-PCOptiSetting -Name $prop.Name -Value $prop.Value }
    }
    $results = @()
    if ($ApplyTweaks -and $cfg.Tweaks) { $results = @(Invoke-PCOptiTweak -Id @($cfg.Tweaks)) }
    return [pscustomobject]@{ Profiles = @($cfg.Profiles).Count; Tweaks = @($cfg.Tweaks); Applied = $results }
}
