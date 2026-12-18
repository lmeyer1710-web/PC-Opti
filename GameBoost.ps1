<#
.SYNOPSIS
    GameBoost - reversible Windows 10/11 gaming tweaks.

.DESCRIPTION
    Applies well-established performance tweaks for gaming. Before anything
    changes it:
      * creates a System Restore point, and
      * records the ORIGINAL value of every setting it touches in
        %ProgramData%\GameBoost\original-values.json
    Menu option "Revert" puts every setting back exactly as it was.

    Run it from Windows PowerShell (it will ask for admin rights):
        powershell -ExecutionPolicy Bypass -File .\GameBoost.ps1
    Preview without changing anything:
        powershell -ExecutionPolicy Bypass -File .\GameBoost.ps1 -DryRun

    Note: per-user (HKCU) tweaks apply to the account that approves the admin
    prompt. Run it from your own account and make sure that account is an admin.
#>
[CmdletBinding()]
param([switch]$DryRun)

# ---------- Self-elevate ----------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $argList = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($DryRun) { $argList += ' -DryRun' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    exit
}

$ErrorActionPreference = 'Stop'
$StateDir  = Join-Path $env:ProgramData 'GameBoost'
$StateFile = Join-Path $StateDir 'original-values.json'
$script:RestoreDone = $false

# ---------- Tweak definitions ----------
$MMCSS = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'

$Tweaks = @(
    @{ Desc = 'Switch to Ultimate/High Performance power plan'; Recommended = $true; Restart = $false; Custom = $true
       Apply = {
           param($state)
           if (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue) {
               Write-Warning '  Laptop detected: this plan drains the battery faster and runs warmer. Best used while plugged in.'
           }
           if (-not $state.PowerScheme) { $state.PowerScheme = Get-ActiveSchemeGuid }
           if ($DryRun) { Write-Host '  [dry run] would switch to Ultimate/High Performance plan'; return }

           $target = $null
           $line = powercfg /list | Where-Object { $_ -match 'Ultimate Performance' } | Select-Object -First 1
           if ($line -and $line -match '([0-9a-fA-F-]{36})') { $target = $Matches[1] }
           else {
               $out = (powercfg /duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>$null) | Out-String
               if ($out -match '([0-9a-fA-F-]{36})') { $target = $Matches[1] }
           }
           if (-not $target) {
               $target = '8c5e7fd1-ce92-466d-be55-c3230f1b1c3d'
               Write-Host '  Ultimate Performance not available; using High Performance.'
           }
           powercfg /setactive $target
           if ($LASTEXITCODE -ne 0) { throw "powercfg couldn't switch plans (some Modern Standby laptops only allow Balanced)." }
           Write-Host "  Active plan: $target"
       } }

    @{ Desc = 'Turn on Game Mode'; Recommended = $true; Restart = $false; Values = @(
        @{ Path = 'HKCU:\Software\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; Value = 1; Type = 'DWord' }
        @{ Path = 'HKCU:\Software\Microsoft\GameBar'; Name = 'AllowAutoGameMode';   Value = 1; Type = 'DWord' }) }

    @{ Desc = 'Hardware-accelerated GPU scheduling (needs a supported GPU + current driver)'; Recommended = $true; Restart = $true; Values = @(
        @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; Name = 'HwSchMode'; Value = 2; Type = 'DWord' }) }

    @{ Desc = 'Turn off Xbox Game Bar background recording (Game DVR)'; Recommended = $true; Restart = $false; Values = @(
        @{ Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_Enabled'; Value = 0; Type = 'DWord' }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'; Name = 'AppCaptureEnabled'; Value = 0; Type = 'DWord' }) }

    @{ Desc = 'Give games higher CPU/GPU scheduling priority (MMCSS)'; Recommended = $true; Restart = $true; Values = @(
        @{ Path = $MMCSS; Name = 'SystemResponsiveness';   Value = 10; Type = 'DWord' }
        @{ Path = $MMCSS; Name = 'NetworkThrottlingIndex'; Value = -1; Type = 'DWord' }   # -1 = 0xFFFFFFFF (off)
        @{ Path = "$MMCSS\Tasks\Games"; Name = 'GPU Priority';        Value = 8;      Type = 'DWord' }
        @{ Path = "$MMCSS\Tasks\Games"; Name = 'Priority';            Value = 6;      Type = 'DWord' }
        @{ Path = "$MMCSS\Tasks\Games"; Name = 'Scheduling Category'; Value = 'High'; Type = 'String' }
        @{ Path = "$MMCSS\Tasks\Games"; Name = 'SFIO Priority';       Value = 'High'; Type = 'String' }) }

    @{ Desc = 'Turn off mouse acceleration (raw 1:1 aim; sign out to apply)'; Recommended = $false; Restart = $true; Values = @(
        @{ Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseSpeed';      Value = '0'; Type = 'String' }
        @{ Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseThreshold1'; Value = '0'; Type = 'String' }
        @{ Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseThreshold2'; Value = '0'; Type = 'String' }) }

    @{ Desc = 'Visual effects for performance + no transparency (sign out to apply)'; Recommended = $false; Restart = $true; Values = @(
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; Name = 'VisualFXSetting'; Value = 2; Type = 'DWord' }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name = 'EnableTransparency'; Value = 0; Type = 'DWord' }) }

    @{ Desc = 'Stop Store apps running in the background (mainly Windows 10)'; Recommended = $false; Restart = $false; Values = @(
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications'; Name = 'GlobalUserDisabled'; Value = 1; Type = 'DWord' }) }
)

# ---------- Helpers ----------
function Get-ActiveSchemeGuid {
    $o = (powercfg /getactivescheme) | Out-String
    if ($o -match '([0-9a-fA-F-]{36})') { return $Matches[1] }
    return $null
}

function Load-State {
    if (Test-Path $StateFile) {
        $s = Get-Content $StateFile -Raw | ConvertFrom-Json
        $s.Registry = @($s.Registry)
        if (-not ($s.PSObject.Properties.Name -contains 'PowerScheme')) { $s | Add-Member PowerScheme $null }
        return $s
    }
    return [pscustomobject]@{ Registry = @(); PowerScheme = $null }
}

function Save-State($state) {
    if (-not (Test-Path $StateDir)) { New-Item -ItemType Directory -Path $StateDir -Force | Out-Null }
    ConvertTo-Json -InputObject $state -Depth 5 | Set-Content -Path $StateFile -Encoding UTF8
}

# Record a value's original state - only the first time we ever touch it,
# so running the script twice never overwrites the true original.
function Save-Original($state, $v) {
    $key = "$($v.Path)|$($v.Name)"
    if ($state.Registry | Where-Object { $_.Key -eq $key }) { return }
    $existed = $false; $old = $null; $kind = $null
    if (Test-Path $v.Path) {
        $item = Get-Item $v.Path
        if ($item.GetValueNames() -contains $v.Name) {
            $existed = $true
            $old  = $item.GetValue($v.Name, $null, 'DoNotExpandEnvironmentNames')
            $kind = $item.GetValueKind($v.Name).ToString()
        }
    }
    $state.Registry += [pscustomobject]@{ Key = $key; Path = $v.Path; Name = $v.Name; Existed = $existed; Value = $old; Kind = $kind }
}

function Set-RegValue($v) {
    if ($DryRun) { Write-Host "  [dry run] $($v.Path)\$($v.Name) = $($v.Value)"; return }
    if (-not (Test-Path $v.Path)) { New-Item -Path $v.Path -Force | Out-Null }
    New-ItemProperty -Path $v.Path -Name $v.Name -Value $v.Value -PropertyType $v.Type -Force | Out-Null
    Write-Host "  set $($v.Name) = $($v.Value)"
}

function New-SafetyRestorePoint {
    if ($DryRun) { return $true }
    try {
        Write-Host 'Creating a System Restore point (can take a minute)...'
        Checkpoint-Computer -Description 'GameBoost - before tweaks' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-Host 'Restore point created.' -ForegroundColor Green
        return $true
    } catch {
        Write-Warning "Couldn't create a restore point: $($_.Exception.Message)"
        Write-Warning 'Usually System Protection is off, or Windows already made one in the last 24 hours.'
        $a = Read-Host 'Continue anyway? Original values are still backed up for Revert. (y/N)'
        return ($a -match '^[yY]')
    }
}

function Invoke-Tweaks($list) {
    if (-not $script:RestoreDone) {
        if (-not (New-SafetyRestorePoint)) { Write-Host 'Cancelled.'; return }
        $script:RestoreDone = $true
    }
    $state = Load-State
    $restart = $false
    foreach ($t in $list) {
        Write-Host "-> $($t.Desc)" -ForegroundColor Cyan
        try {
            if ($t.Custom) { & $t.Apply $state }
            else { foreach ($v in $t.Values) { Save-Original $state $v; Set-RegValue $v } }
            if (-not $DryRun) { Save-State $state }
            if ($t.Restart) { $restart = $true }
        } catch {
            Write-Warning "  Skipped: $($_.Exception.Message)"
        }
    }
    Write-Host ''
    if ($DryRun) { Write-Host 'Dry run finished - nothing was changed.' -ForegroundColor Yellow }
    else {
        Write-Host "Done. Original values saved to $StateFile" -ForegroundColor Green
        if ($restart) { Write-Host 'Restart your PC for every change to take effect.' -ForegroundColor Yellow }
    }
}

function Invoke-Revert {
    if (-not (Test-Path $StateFile)) { Write-Host 'Nothing to revert - no backup found.'; return }
    $state = Load-State
    foreach ($r in $state.Registry) {
        try {
            if ($DryRun) { Write-Host "  [dry run] restore $($r.Path)\$($r.Name)"; continue }
            if ($r.Existed) {
                if (-not (Test-Path $r.Path)) { New-Item -Path $r.Path -Force | Out-Null }
                New-ItemProperty -Path $r.Path -Name $r.Name -Value $r.Value -PropertyType $r.Kind -Force | Out-Null
                Write-Host "  restored $($r.Name)"
            } else {
                Remove-ItemProperty -Path $r.Path -Name $r.Name -ErrorAction SilentlyContinue
                Write-Host "  removed $($r.Name) (wasn't set before)"
            }
        } catch { Write-Warning "  Couldn't restore $($r.Name): $($_.Exception.Message)" }
    }
    if ($state.PowerScheme) {
        if ($DryRun) { Write-Host "  [dry run] reactivate power plan $($state.PowerScheme)" }
        else { powercfg /setactive $state.PowerScheme; Write-Host "  power plan restored ($($state.PowerScheme))" }
    }
    if (-not $DryRun) {
        Remove-Item $StateFile -Force
        Write-Host 'Everything reverted. Restart to finish.' -ForegroundColor Green
    }
}

function Clear-TempFiles {
    $dirs = @($env:TEMP, (Join-Path $env:windir 'Temp'))
    $a = Read-Host "Delete temporary files in $($dirs -join ' and ')? Files in use are skipped. (y/N)"
    if ($a -notmatch '^[yY]') { return }
    $before = 0; $after = 0
    foreach ($d in $dirs) {
        $items = Get-ChildItem $d -Force -Recurse -ErrorAction SilentlyContinue
        $before += ($items | Where-Object { -not $_.PSIsContainer } | Measure-Object Length -Sum).Sum
        if ($DryRun) { continue }
        Get-ChildItem $d -Force -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        $after += (Get-ChildItem $d -Force -Recurse -ErrorAction SilentlyContinue |
            Where-Object { -not $_.PSIsContainer } | Measure-Object Length -Sum).Sum
    }
    if ($DryRun) { Write-Host ('[dry run] about {0:N0} MB could be freed' -f ($before / 1MB)) }
    else { Write-Host ('Freed about {0:N0} MB.' -f (($before - $after) / 1MB)) -ForegroundColor Green }
}

function Show-Startup {
    Write-Host 'Programs that launch at sign-in (turn off the ones you do not need in Task Manager > Startup apps):' -ForegroundColor Cyan
    Get-CimInstance Win32_StartupCommand |
        Select-Object Name, Location, Command | Format-Table -AutoSize -Wrap | Out-Host
}

function Select-Tweaks {
    for ($i = 0; $i -lt $Tweaks.Count; $i++) {
        $mark = if ($Tweaks[$i].Recommended) { '[recommended]' } else { '' }
        Write-Host ('  {0}. {1} {2}' -f ($i + 1), $Tweaks[$i].Desc, $mark)
    }
    $pick = Read-Host 'Enter numbers separated by commas (e.g. 1,2,6)'
    $chosen = foreach ($n in ($pick -split '[,\s]+')) {
        $idx = 0
        if ([int]::TryParse($n, [ref]$idx) -and $idx -ge 1 -and $idx -le $Tweaks.Count) { $Tweaks[$idx - 1] }
    }
    if ($chosen) { Invoke-Tweaks @($chosen) } else { Write-Host 'Nothing selected.' }
}

# ---------- Menu ----------
while ($true) {
    Write-Host ''
    Write-Host '=========== GameBoost ===========' -ForegroundColor Magenta
    if ($DryRun) { Write-Host '   DRY RUN - nothing will change' -ForegroundColor Yellow }
    Write-Host '  1. Apply recommended tweaks'
    Write-Host '  2. Choose tweaks one by one'
    Write-Host '  3. Clean temporary files'
    Write-Host '  4. Show startup programs'
    Write-Host '  5. Revert everything GameBoost changed'
    Write-Host '  Q. Quit'
    switch ((Read-Host 'Choose').Trim().ToUpper()) {
        '1' { Invoke-Tweaks @($Tweaks | Where-Object { $_.Recommended }) }
        '2' { Select-Tweaks }
        '3' { Clear-TempFiles }
        '4' { Show-Startup }
        '5' { Invoke-Revert }
        'Q' { return }
        default { Write-Host 'Pick 1-5 or Q.' }
    }
}
