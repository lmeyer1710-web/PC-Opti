# Reversible system tweaks. Every original value is saved before it changes.
#
# A tweak is either a list of registry Values, or Custom with three scriptblocks:
#   Apply { param($State, $DryRun) ... return 'message' }   records what it needs in $State
#   Test  { return $true/$false }                            is it currently in effect?
#   Undo  { param($State) ... }                              optional; registry values backed up
#                                                            with Backup-PCOptiRegValue are restored automatically

$script:UltimateSchemeTemplate = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$script:HighPerfScheme = '8c5e7fd1-ce92-466d-be55-c3230f1b1c3d'
$script:MMCSS = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
$script:DxPrefs = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
$script:RestoreTaskName = 'PCOpti Daily Restore Point'

function Get-PCOptiTweak {
    [CmdletBinding()]
    param([string[]]$Id)
    $all = @(
        @{ Id = 'PowerPlan'; Recommended = $true; Restart = $false; Custom = $true
            Desc = 'Ultimate/High Performance power plan'
            Note = 'Uses more power. On a laptop, best while plugged in. Game profiles can do this only while you play instead.'
            Apply = {
                param($State, $DryRun)
                if (-not $State.PowerScheme) { $a = Get-PCOptiActiveScheme; if ($a) { $State.PowerScheme = $a.Guid } }
                if ($DryRun) { return 'Would switch to Ultimate/High Performance plan' }
                return "Active plan $(Enable-PCOptiPerformancePlan)"
            }
            Test = { Test-PCOptiPerformancePlanActive }
            Undo = { param($State) if ($State.PowerScheme) { powercfg /setactive $State.PowerScheme | Out-Null } } }

        @{ Id = 'GameMode'; Recommended = $true; Restart = $false
            Desc = 'Turn on Game Mode'; Note = ''
            Values = @(
                @{ Path = 'HKCU:\Software\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; Value = 1; Type = 'DWord' }
                @{ Path = 'HKCU:\Software\Microsoft\GameBar'; Name = 'AllowAutoGameMode'; Value = 1; Type = 'DWord' }) }

        @{ Id = 'GpuScheduling'; Recommended = $true; Restart = $true; Requires = 'GpuScheduling'
            Desc = 'Hardware-accelerated GPU scheduling'; Note = 'Needs a supported GPU and a current driver.'
            Values = @(
                @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; Name = 'HwSchMode'; Value = 2; Type = 'DWord' }) }

        @{ Id = 'WindowedGameOpt'; Recommended = $true; Restart = $false; Custom = $true; Requires = 'Windows11'
            Desc = 'Optimizations for windowed games (Windows 11)'
            Note = 'Lower latency in borderless/windowed DirectX 10-11 games. Ignored on Windows 10.'
            Apply = {
                param($State, $DryRun)
                Backup-PCOptiRegValue -State $State -Path $script:DxPrefs -Name 'DirectXUserGlobalSettings'
                $cur = Get-PCOptiRegValue -Path $script:DxPrefs -Name 'DirectXUserGlobalSettings'
                $new = Set-PCOptiSettingString -Text $(if ($cur) { [string]$cur.Value } else { '' }) -Key 'SwapEffectUpgradeEnable' -Value '1'
                if ($DryRun) { return "Would set DirectXUserGlobalSettings=$new" }
                Set-PCOptiRegValue -Path $script:DxPrefs -Name 'DirectXUserGlobalSettings' -Value $new -Type 'String'
                return "DirectXUserGlobalSettings=$new"
            }
            Test = {
                $cur = Get-PCOptiRegValue -Path $script:DxPrefs -Name 'DirectXUserGlobalSettings'
                return [bool]($cur -and [string]$cur.Value -match '(^|;)SwapEffectUpgradeEnable=1(;|$)')
            } }

        @{ Id = 'GameDvrOff'; Recommended = $true; Restart = $false
            Desc = 'Turn off Xbox Game Bar background recording'; Note = 'Stops automatic clip capture.'
            Values = @(
                @{ Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_Enabled'; Value = 0; Type = 'DWord' }
                @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'; Name = 'AppCaptureEnabled'; Value = 0; Type = 'DWord' }) }

        @{ Id = 'GamePriority'; Recommended = $true; Restart = $true
            Desc = 'Higher CPU/GPU scheduling priority for games (MMCSS)'; Note = ''
            Values = @(
                @{ Path = $script:MMCSS; Name = 'SystemResponsiveness'; Value = 10; Type = 'DWord' }
                @{ Path = $script:MMCSS; Name = 'NetworkThrottlingIndex'; Value = -1; Type = 'DWord' }  # -1 = 0xFFFFFFFF (off)
                @{ Path = "$script:MMCSS\Tasks\Games"; Name = 'GPU Priority'; Value = 8; Type = 'DWord' }
                @{ Path = "$script:MMCSS\Tasks\Games"; Name = 'Priority'; Value = 6; Type = 'DWord' }
                @{ Path = "$script:MMCSS\Tasks\Games"; Name = 'Scheduling Category'; Value = 'High'; Type = 'String' }
                @{ Path = "$script:MMCSS\Tasks\Games"; Name = 'SFIO Priority'; Value = 'High'; Type = 'String' }) }

        @{ Id = 'DailyRestorePoint'; Recommended = $true; Restart = $false; Custom = $true
            Desc = 'Automatic daily restore point'
            Note = 'Turns on System Protection for the Windows drive and makes a restore point every day, so any change can be rolled back.'
            Apply = {
                param($State, $DryRun)
                if ($DryRun) { return "Would create scheduled task '$script:RestoreTaskName'" }
                Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
                $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -Command `"Checkpoint-Computer -Description 'PCOpti daily' -RestorePointType MODIFY_SETTINGS`""
                $trigger = New-ScheduledTaskTrigger -Daily -At '3:17am'
                $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
                $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
                Register-ScheduledTask -TaskName $script:RestoreTaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
                return 'Daily restore point task created (runs at 3:17 AM, or at next start if the PC was off).'
            }
            Test = { [bool](Get-ScheduledTask -TaskName $script:RestoreTaskName -ErrorAction SilentlyContinue) }
            Undo = { param($State) Unregister-ScheduledTask -TaskName $script:RestoreTaskName -Confirm:$false -ErrorAction SilentlyContinue } }

        @{ Id = 'PowerThrottlingOff'; Recommended = $false; Restart = $true
            Desc = 'Turn off power throttling of background apps'
            Note = 'Stops Windows slowing background work (voice chat, streaming, overlays) on hybrid Intel CPUs and laptops. Uses more power.'
            Values = @(
                @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'; Name = 'PowerThrottlingOff'; Value = 1; Type = 'DWord' }) }

        @{ Id = 'GlobalTimerRes'; Recommended = $false; Restart = $true; Custom = $true; Requires = 'Windows11'
            Desc = 'Global timer resolution requests (Windows 11)'
            Note = 'Lets a game''s high-precision timer request apply system-wide again, as before Windows 10 2004. Can improve frame pacing in some games; many PCs see no difference. Restart, then A/B test with a benchmark.'
            Apply = {
                param($State, $DryRun)
                if ([int](Get-CimInstance Win32_OperatingSystem).BuildNumber -lt 22000) { throw 'Windows 11 only.' }
                $k = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'
                Backup-PCOptiRegValue -State $State -Path $k -Name 'GlobalTimerResolutionRequests'
                if ($DryRun) { return 'Would set GlobalTimerResolutionRequests=1' }
                Set-PCOptiRegValue -Path $k -Name 'GlobalTimerResolutionRequests' -Value 1 -Type 'DWord'
                return 'GlobalTimerResolutionRequests=1 (restart to apply)'
            }
            Test = {
                $v = Get-PCOptiRegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel' -Name 'GlobalTimerResolutionRequests'
                return [bool]($v -and [int]$v.Value -eq 1)
            } }

        @{ Id = 'StickyKeysOff'; Recommended = $false; Restart = $false
            Desc = 'No Sticky Keys pop-up from pressing Shift 5 times'; Note = 'Stops the pop-up that minimizes your game.'
            Values = @(
                @{ Path = 'HKCU:\Control Panel\Accessibility\StickyKeys'; Name = 'Flags'; Value = '506'; Type = 'String' }
                @{ Path = 'HKCU:\Control Panel\Accessibility\ToggleKeys'; Name = 'Flags'; Value = '58'; Type = 'String' }
                @{ Path = 'HKCU:\Control Panel\Accessibility\Keyboard Response'; Name = 'Flags'; Value = '122'; Type = 'String' }) }

        @{ Id = 'MouseAccelOff'; Recommended = $false; Restart = $true
            Desc = 'Turn off mouse acceleration'; Note = 'Raw 1:1 aim. Sign out to apply.'
            Values = @(
                @{ Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseSpeed'; Value = '0'; Type = 'String' }
                @{ Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseThreshold1'; Value = '0'; Type = 'String' }
                @{ Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseThreshold2'; Value = '0'; Type = 'String' }) }

        @{ Id = 'VisualPerf'; Recommended = $false; Restart = $true
            Desc = 'Visual effects for performance, no transparency'; Note = 'Windows looks plainer. Sign out to apply.'
            Values = @(
                @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; Name = 'VisualFXSetting'; Value = 2; Type = 'DWord' }
                @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name = 'EnableTransparency'; Value = 0; Type = 'DWord' }) }

        @{ Id = 'BackgroundAppsOff'; Recommended = $false; Restart = $false; Requires = 'Windows10Only'
            Desc = 'Stop Store apps running in the background'; Note = 'Mainly affects Windows 10.'
            Values = @(
                @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications'; Name = 'GlobalUserDisabled'; Value = 1; Type = 'DWord' }) }
    )
    if ($Id) { return @($all | Where-Object { $Id -contains $_.Id }) }
    return $all
}

# Sets Key=Value inside a "A=1;B=2;" style string, keeping the other entries.
function Set-PCOptiSettingString {
    param([AllowEmptyString()][string]$Text, [Parameter(Mandatory)][string]$Key, [Parameter(Mandatory)][string]$Value)
    $parts = @($Text -split ';' | Where-Object { $_ -and ($_ -notmatch "^\s*$([regex]::Escape($Key))=") })
    $parts += "$Key=$Value"
    return (($parts -join ';') + ';')
}

# ---------- registry with backup ----------

function Get-PCOptiRegValue {
    param([string]$Path, [string]$Name)
    if (-not (Test-Path $Path)) { return $null }
    $item = Get-Item -Path $Path
    if ($item.GetValueNames() -notcontains $Name) { return $null }
    return [pscustomobject]@{
        Value = $item.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
        Kind  = $item.GetValueKind($Name).ToString()
    }
}

function New-PCOptiState {
    return [pscustomobject]@{ Registry = @(); PowerScheme = $null; Applied = @() }
}

function Read-PCOptiState {
    param([string]$File = 'original-values.json')
    $s = Read-PCOptiJson -Path (Get-PCOptiPath $File) -Default $null
    if (-not $s) { return (New-PCOptiState) }
    foreach ($p in 'Registry', 'Applied') {
        if (-not ($s.PSObject.Properties.Name -contains $p)) { $s | Add-Member $p @() }
        $s.$p = @($s.$p | Where-Object { $_ })
    }
    if (-not ($s.PSObject.Properties.Name -contains 'PowerScheme')) { $s | Add-Member PowerScheme $null }
    return $s
}

function Save-PCOptiState {
    param([Parameter(Mandatory)]$State, [string]$File = 'original-values.json')
    Write-PCOptiJson -Path (Get-PCOptiPath $File) -InputObject $State
}

# Records a value's original state the first time it is touched, so applying
# twice never overwrites the true original.
function Backup-PCOptiRegValue {
    param([Parameter(Mandatory)]$State, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name)
    $key = "$Path|$Name"
    if ($State.Registry | Where-Object { $_.Key -eq $key }) { return }
    $cur = Get-PCOptiRegValue -Path $Path -Name $Name
    $State.Registry += [pscustomobject]@{
        Key = $key; Path = $Path; Name = $Name
        Existed = [bool]$cur
        Value = $(if ($cur) { $cur.Value } else { $null })
        Kind = $(if ($cur) { $cur.Kind } else { $null })
    }
}

function Set-PCOptiRegValue {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][AllowEmptyString()]$Value, [Parameter(Mandatory)][string]$Type)
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}

function Restore-PCOptiRegValue {
    param([Parameter(Mandatory)]$Entry)
    if ($Entry.Existed) {
        $value = $Entry.Value
        if ($Entry.Kind -eq 'MultiString') { $value = [string[]]@($value) }
        if ($Entry.Kind -eq 'Binary') { $value = [byte[]]@($value) }
        if ($null -eq $value) { $value = '' }
        Set-PCOptiRegValue -Path $Entry.Path -Name $Entry.Name -Value $value -Type $Entry.Kind
    }
    elseif (Test-Path $Entry.Path) {
        Remove-ItemProperty -Path $Entry.Path -Name $Entry.Name -ErrorAction SilentlyContinue
    }
}

# ---------- power plans ----------

function Get-PCOptiActiveScheme {
    $o = (powercfg /getactivescheme) | Out-String
    if ($o -match '([0-9a-fA-F]{8}-[0-9a-fA-F-]{27})\s+\((.+)\)') {
        return [pscustomobject]@{ Guid = $Matches[1]; Name = $Matches[2] }
    }
    return $null
}

# Activates Ultimate Performance (creating it if needed) or High Performance. Returns the GUID used.
function Enable-PCOptiPerformancePlan {
    $target = $null
    foreach ($line in (powercfg /list)) {
        if ($line -match 'Ultimate Performance' -and $line -match '([0-9a-fA-F]{8}-[0-9a-fA-F-]{27})') { $target = $Matches[1]; break }
    }
    if (-not $target) {
        $out = (powercfg /duplicatescheme $script:UltimateSchemeTemplate 2>$null) | Out-String
        if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F-]{27})') { $target = $Matches[1] }
    }
    if (-not $target) { $target = $script:HighPerfScheme }
    powercfg /setactive $target | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Windows wouldn't switch power plans (some Modern Standby laptops only allow Balanced)." }
    return $target
}

function Test-PCOptiPerformancePlanActive {
    $a = Get-PCOptiActiveScheme
    if (-not $a) { return $false }
    return ($a.Guid -eq $script:HighPerfScheme -or $a.Name -match 'Ultimate Performance|High performance')
}

# ---------- status, apply, revert ----------

function Test-PCOptiTweakActive {
    param([Parameter(Mandatory)]$Tweak)
    try {
        if ($Tweak.Custom) { return [bool](& $Tweak.Test) }
        foreach ($v in $Tweak.Values) {
            $cur = Get-PCOptiRegValue -Path $v.Path -Name $v.Name
            if (-not $cur -or [string]$cur.Value -ne [string]$v.Value) { return $false }
        }
        return $true
    }
    catch { return $false }
}

# Whether a tweak applies to this PC (see Compat.ps1).
function Get-PCOptiTweakSupport {
    param([Parameter(Mandatory)]$Tweak)
    if (-not $Tweak.Requires) { return [pscustomobject]@{ Supported = $true; Why = '' } }
    $f = Get-PCOptiFeature -Id $Tweak.Requires
    if ($f -and $f.Status -eq 'NotSupported') { return [pscustomobject]@{ Supported = $false; Why = $f.Why } }
    return [pscustomobject]@{ Supported = $true; Why = '' }
}

function Get-PCOptiTweakStatus {
    [CmdletBinding()]
    param()
    foreach ($t in (Get-PCOptiTweak)) {
        $support = Get-PCOptiTweakSupport -Tweak $t
        [pscustomobject]@{ Id = $t.Id; Desc = $t.Desc; Recommended = $t.Recommended; Active = (Test-PCOptiTweakActive -Tweak $t); Restart = $t.Restart; Note = $t.Note
            Supported = $support.Supported; Why = $support.Why }
    }
}

function New-PCOptiRestorePoint {
    param([string]$Description = 'PCOpti - before changes')
    try {
        $warn = $null
        Checkpoint-Computer -Description $Description -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningVariable warn -WarningAction SilentlyContinue
        if ($warn) { return [pscustomobject]@{ Ok = $true; Message = 'Windows already made a restore point in the last 24 hours; using that one.' } }
        return [pscustomobject]@{ Ok = $true; Message = 'Restore point created.' }
    }
    catch {
        return [pscustomobject]@{ Ok = $false; Message = "Couldn't create a restore point: $($_.Exception.Message). System Protection may be off." }
    }
}

function Invoke-PCOptiTweak {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Id, [switch]$DryRun, [switch]$Force)
    $state = Read-PCOptiState
    foreach ($t in (Get-PCOptiTweak -Id $Id)) {
        $result = [pscustomobject]@{ Id = $t.Id; Desc = $t.Desc; Result = 'Applied'; Message = ''; Restart = $t.Restart }
        if (-not $Force) {
            $sup = Get-PCOptiTweakSupport -Tweak $t
            if (-not $sup.Supported) { $result.Result = 'NotSupported'; $result.Message = $sup.Why; $result.Restart = $false; $result; continue }
        }
        try {
            if ($t.Custom) { $result.Message = [string](& $t.Apply $state ([bool]$DryRun)) }
            else {
                $msgs = @()
                foreach ($v in $t.Values) {
                    Backup-PCOptiRegValue -State $state -Path $v.Path -Name $v.Name
                    if ($DryRun) { $msgs += "$($v.Name)=$($v.Value)" }
                    else { Set-PCOptiRegValue -Path $v.Path -Name $v.Name -Value $v.Value -Type $v.Type }
                }
                if ($DryRun) { $result.Message = 'Would set ' + ($msgs -join ', ') }
            }
            if ($DryRun) { $result.Result = 'DryRun' }
            else {
                if ($state.Applied -notcontains $t.Id) { $state.Applied += $t.Id }
                Save-PCOptiState -State $state
            }
            Write-PCOptiLog "tweak $($t.Id): $($result.Result) $($result.Message)"
        }
        catch {
            $result.Result = 'Skipped'; $result.Message = $_.Exception.Message
            Write-PCOptiLog "tweak $($t.Id) failed: $($_.Exception.Message)" -File 'errors.log'
        }
        $result
    }
}

# Reverts the given tweaks, or everything PCOpti changed when -Id is omitted.
function Undo-PCOptiTweak {
    [CmdletBinding()]
    param([string[]]$Id, [switch]$DryRun)
    $file = Get-PCOptiPath 'original-values.json'
    $legacy = if ($env:ProgramData) { Join-Path $env:ProgramData 'GameBoost\original-values.json' } else { '' }
    if (-not (Test-Path $file) -and $legacy -and (Test-Path $legacy)) { Copy-Item $legacy $file }
    if (-not (Test-Path $file)) { return [pscustomobject]@{ Item = '(none)'; Result = 'Nothing to revert' } }
    $state = Read-PCOptiState
    $tweaks = if ($Id) { Get-PCOptiTweak -Id $Id } else { Get-PCOptiTweak }

    foreach ($t in $tweaks) {
        # registry values this tweak owns
        $keys = @()
        if ($t.Values) { $keys = @($t.Values | ForEach-Object { "$($_.Path)|$($_.Name)" }) }
        if ($t.Id -eq 'WindowedGameOpt') { $keys = @("$script:DxPrefs|DirectXUserGlobalSettings") }
        if ($t.Id -eq 'GlobalTimerRes') { $keys = @('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel|GlobalTimerResolutionRequests') }
        foreach ($r in @($state.Registry | Where-Object { $keys -contains $_.Key })) {
            $out = [pscustomobject]@{ Item = "$($t.Id): $($r.Name)"; Result = 'Restored' }
            try { if ($DryRun) { $out.Result = 'DryRun' } else { Restore-PCOptiRegValue -Entry $r; $state.Registry = @($state.Registry | Where-Object { $_.Key -ne $r.Key }) } }
            catch { $out.Result = "Failed: $($_.Exception.Message)" }
            $out
        }
        if ($t.Custom -and $t.Undo -and ($state.Applied -contains $t.Id)) {
            $out = [pscustomobject]@{ Item = $t.Id; Result = 'Restored' }
            try { if ($DryRun) { $out.Result = 'DryRun' } else { & $t.Undo $state; if ($t.Id -eq 'PowerPlan') { $state.PowerScheme = $null } } }
            catch { $out.Result = "Failed: $($_.Exception.Message)" }
            $out
        }
        if (-not $DryRun) { $state.Applied = @($state.Applied | Where-Object { $_ -ne $t.Id }) }
    }
    # Old GameBoost backups have no Applied list but may still hold a power plan.
    if (-not $Id -and $state.PowerScheme -and -not $DryRun) { powercfg /setactive $state.PowerScheme | Out-Null; $state.PowerScheme = $null }

    if (-not $DryRun) {
        if (@($state.Registry).Count -eq 0 -and @($state.Applied).Count -eq 0 -and -not $state.PowerScheme) {
            Remove-Item $file -Force
            if ($legacy -and (Test-Path $legacy)) { Remove-Item $legacy -Force }
        }
        else { Save-PCOptiState -State $state }
        Write-PCOptiLog "reverted: $(if ($Id) { $Id -join ',' } else { 'all' })"
    }
}

# ---------- housekeeping ----------

function Clear-PCOptiTemp {
    [CmdletBinding()]
    param([switch]$DryRun)
    $dirs = @($env:TEMP, (Join-Path $env:windir 'Temp'))
    $before = 0; $after = 0
    foreach ($d in $dirs) {
        if (-not (Test-Path $d)) { continue }
        $before += [double](Get-ChildItem $d -Force -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        if ($DryRun) { continue }
        Get-ChildItem $d -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        $after += [double](Get-ChildItem $d -Force -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    }
    if ($DryRun) { return [pscustomobject]@{ FreedMB = 0; CouldFreeMB = [math]::Round($before / 1MB) } }
    return [pscustomobject]@{ FreedMB = [math]::Round(($before - $after) / 1MB); CouldFreeMB = [math]::Round($before / 1MB) }
}

function Get-PCOptiStartupItem {
    Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue | Select-Object Name, Location, Command
}
