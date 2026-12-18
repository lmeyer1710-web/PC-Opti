<#
.SYNOPSIS
    PC-Opti - measure-first Windows gaming optimizer.

.DESCRIPTION
    Double-click Start-PCOpti.bat for the window, or run from PowerShell:
        powershell -ExecutionPolicy Bypass -File .\PCOpti.ps1            # text menu
        powershell -ExecutionPolicy Bypass -File .\PCOpti.ps1 -Gui       # window
        powershell -ExecutionPolicy Bypass -File .\PCOpti.ps1 -Health    # health report only
        powershell -ExecutionPolicy Bypass -File .\PCOpti.ps1 -DryRun    # preview tweaks, change nothing
    -Watch runs the game-profile watcher (used by the "Start with Windows" task; no admin needed).
#>
[CmdletBinding()]
param(
    [switch]$Gui,
    [switch]$Health,
    [switch]$CpuLoadTest,
    [switch]$Network,
    [switch]$Watch,
    [switch]$FanService,
    [string]$DataDir,
    [switch]$DryRun
)

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path $here 'PCOpti\PCOpti.psd1') -Force -DisableNameChecking

if ($DataDir) { $env:PCOPTI_DATA = $DataDir }
if ($Watch) { Start-PCOptiWatcher; return }
if ($FanService) { Start-PCOptiFanService; return }   # started by the 'PCOpti Fan Control' task as SYSTEM

# Everything else needs admin rights (registry, power plans, restore points, PresentMon).
if (-not (Test-PCOptiAdmin)) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$($MyInvocation.MyCommand.Path)`"")
    foreach ($kv in $PSBoundParameters.GetEnumerator()) {
        if ($kv.Value -is [System.Management.Automation.SwitchParameter]) { if ($kv.Value.IsPresent) { $argList += "-$($kv.Key)" } }
        else { $argList += "-$($kv.Key)"; $argList += '"' + ([string]$kv.Value).TrimEnd('\') + '"' }
    }
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList $argList }
    catch { Write-Host 'PC-Opti needs admin rights to change system settings. Run it again and click Yes.' -ForegroundColor Yellow; Read-Host 'Press Enter to close' | Out-Null }
    return
}

function Show-Table { param($Items) $Items | Format-Table -AutoSize -Wrap | Out-Host }

function Read-YesNo {
    param([string]$Prompt)
    return ((Read-Host "$Prompt (y/N)") -match '^[yY]')
}

$script:RestoreDone = $false
function Invoke-WithRestorePoint {
    param([string[]]$Ids)
    if (-not $DryRun -and -not $script:RestoreDone) {
        Write-Host 'Creating a System Restore point (can take a minute)...'
        $rp = New-PCOptiRestorePoint
        if ($rp.Ok) { Write-Host $rp.Message -ForegroundColor Green }
        else {
            Write-Warning $rp.Message
            if (-not (Read-YesNo 'Continue anyway? Original values are still saved for Revert.')) { return }
        }
        $script:RestoreDone = $true
    }
    $r = @(Invoke-PCOptiTweak -Id $Ids -DryRun:$DryRun)
    Show-Table ($r | Select-Object Id, Result, Message)
    if ($r | Where-Object { $_.Restart -and $_.Result -eq 'Applied' }) { Write-Host 'Restart your PC for every change to take effect.' -ForegroundColor Yellow }
}

function Invoke-HealthMenu {
    $cpu = $CpuLoadTest -or (Read-YesNo 'Include the 20-second CPU load test?')
    Write-Host 'Checking...'
    $f = Get-PCOptiHealth -IncludeCpuLoadTest:$cpu
    Show-Table ($f | Select-Object Status, Area, Check, Detail)
    foreach ($x in ($f | Where-Object { $_.Status -in 'Problem', 'Warn' -and $_.Fix })) { Write-Host "-> $($x.Check): $($x.Fix)" -ForegroundColor Yellow }
    $path = Save-PCOptiReport -Findings $f
    Write-Host "Report saved: $path"
}

function Invoke-ChooseTweaks {
    $all = @(Get-PCOptiTweakStatus)
    for ($i = 0; $i -lt $all.Count; $i++) {
        $tags = @()
        if ($all[$i].Recommended) { $tags += 'recommended' }
        if ($all[$i].Active) { $tags += 'ON' }
        if (-not $all[$i].Supported) { Write-Host ('  {0,2}. {1}  [not available: {2}]' -f ($i + 1), $all[$i].Desc, $all[$i].Why) -ForegroundColor DarkGray; continue }
        Write-Host ('  {0,2}. {1} {2}' -f ($i + 1), $all[$i].Desc, $(if ($tags) { "[$($tags -join ', ')]" }))
    }
    $pick = Read-Host 'Numbers separated by commas (e.g. 1,2,9)'
    $ids = foreach ($n in ($pick -split '[,\s]+')) { $k = 0; if ([int]::TryParse($n, [ref]$k) -and $k -ge 1 -and $k -le $all.Count) { $all[$k - 1].Id } }
    if ($ids) { Invoke-WithRestorePoint -Ids @($ids) } else { Write-Host 'Nothing selected.' }
}

function Invoke-BenchmarkMenu {
    if (-not (Find-PCOptiPresentMon)) {
        if (-not (Read-YesNo "PresentMon (Intel's free frame-time tool) isn't installed. Download it from its official GitHub releases?")) { return }
        Write-Host "Installed: $(Install-PCOptiPresentMon)"
    }
    $running = Get-Process | Where-Object { $_.MainWindowTitle } | ForEach-Object ProcessName | Sort-Object -Unique
    Write-Host "Running apps with windows: $($running -join ', ')"
    $name = Read-Host 'Game process name'
    if (-not $name) { return }
    $secs = Read-Host 'Seconds to record [60]'; if (-not $secs) { $secs = 60 }
    $label = Read-Host "Label (use 'baseline' for your first run) [run]"; if (-not $label) { $label = 'run' }
    $video = Read-YesNo 'Also record video (for a before/after comparison video)?'
    Write-Host "Switch to the game now. Recording $secs seconds..." -ForegroundColor Cyan
    $r = Invoke-PCOptiBenchmark -ProcessName $name -Seconds ([int]$secs) -Label $label -RecordVideo:$video
    Write-Host ("{0} FPS average, {1} FPS 1% low, {2} FPS 0.1% low, {3} stutters" -f $r.AvgFps, $r.Low1Fps, $r.Low01Fps, $r.Stutters) -ForegroundColor Green
    Show-Table (Compare-PCOptiBenchmark -ProcessName $name)
    if ($video -and $label -ne 'baseline') {
        $base = Get-PCOptiBenchmark -ProcessName $name | Where-Object { $_.Label -eq 'baseline' -and $_.PSObject.Properties.Name -contains 'Video' -and $_.Video } | Select-Object -Last 1
        if ($base -and (Read-YesNo 'Make a side-by-side video against your baseline?')) {
            $latest = Get-PCOptiBenchmark -ProcessName $name | Select-Object -Last 1
            Write-Host "Saved $(New-PCOptiComparisonVideo -Before $base -After $latest -Open)" -ForegroundColor Green
        }
    }
}

function Invoke-ProfileMenu {
    Show-Table (Get-PCOptiProfile | Select-Object Name, ProcessName, Priority, HighPerformanceGpu, PowerPlanBoost, CalmBackground, @{ n = 'CloseApps'; e = { @($_.CloseApps) -join ', ' } })
    $w = Get-PCOptiWatcherStatus
    Write-Host "Watcher: $(if ($w.Running) { 'running' } elseif ($w.Installed) { 'installed, not running' } else { 'off' })"
    switch ((Read-Host 'A = add/edit profile, D = delete, W = start watcher with Windows, R = remove watcher, Enter = back').ToUpper()) {
        'A' {
            $exe = (Read-Host 'Full path to the game .exe (or just the process name)').Trim('"')
            $name = Read-Host "Profile name [$([IO.Path]::GetFileNameWithoutExtension($exe))]"
            if (-not $name) { $name = [IO.Path]::GetFileNameWithoutExtension($exe) }
            $close = Read-Host 'Apps to close while playing, comma-separated (optional)'
            $aff = 'Default'
            try { if ((Get-PCOptiCpuLayout).HasVCache -and (Read-YesNo 'Pin this game to the X3D cache cores?')) { $aff = 'CacheCcd' } } catch { Write-Verbose 'no layout' }
            $cap = 0; $ll = $false
            if (Test-PCOptiNvidia) {
                $c = Read-Host 'NVIDIA FPS cap for this game (0 = off) [0]'; if ($c) { $cap = [int]$c }
                $ll = Read-YesNo 'Turn on NVIDIA Low Latency Mode for this game?'
            }
            $p = Set-PCOptiProfile -Name $name -ProcessName ([IO.Path]::GetFileNameWithoutExtension($exe)) -ExePath $(if ($exe -match '[\\/]') { $exe } else { '' }) `
                -CloseApps @($close -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -CpuAffinity $aff -NvFpsCap $cap -NvLowLatency $ll
            Write-Host "Saved profile $($p.Name)." -ForegroundColor Green
            if (-not (Get-PCOptiWatcherStatus).Installed) { Install-PCOptiWatcher -EntryScript $PSCommandPath; Write-Host 'Watcher turned on: the profile applies automatically whenever the game runs.' -ForegroundColor Green }
        }
        'D' { $n = Read-Host 'Profile name to delete'; if ($n) { Remove-PCOptiProfile -Name $n } }
        'W' { Install-PCOptiWatcher -EntryScript $PSCommandPath; Write-Host 'Watcher installed and started.' -ForegroundColor Green }
        'R' { Uninstall-PCOptiWatcher; Write-Host 'Watcher removed.' }
    }
}

function Invoke-NetworkMenu {
    Write-Host 'Testing your connection (about 30 seconds)...'
    $r = Test-PCOptiNetwork
    Show-Table ($r.Findings | Select-Object Status, Check, Detail)
    Show-Table ($r.Ping | Select-Object Target, AvgMs, MaxMs, JitterMs, LossPct)
    Show-Table ($r.Dns | Select-Object Server, MedianMs, Current)
    if ($r.Recommendation -and (Read-YesNo "Switch DNS to $($r.Recommendation)? (Restore any time from this menu)")) {
        Write-Host "DNS set to $((Set-PCOptiDns -Server $r.Recommendation) -join ', ')"
    }
    elseif (Test-Path (Get-PCOptiPath 'network-state.json')) {
        if (Read-YesNo 'Restore your original DNS?') { Write-Host (Undo-PCOptiDns) }
    }
}

function Invoke-ClaudeMenu {
    if (-not (Test-PCOptiClaudeKey)) {
        Write-Host 'Ask Claude needs an Anthropic API key (console.anthropic.com > API keys). It is stored encrypted for your Windows account.'
        Write-Host 'Or press Enter to copy your report and paste it into the Claude app instead.'
        $k = Read-Host 'API key' -AsSecureString
        if ($k.Length -eq 0) { $n = Copy-PCOptiSummary; Write-Host "Copied ($n characters). Paste it into Claude."; return }
        Set-PCOptiClaudeKey -Key $k
    }
    if (-not (Test-Path (Get-PCOptiPath 'last-health.json'))) { Write-Host 'Tip: run the health check first so Claude has something to work with.' -ForegroundColor Yellow }
    $q = Read-Host 'Question for Claude (optional)'
    Write-Host 'Asking Claude...'
    $r = Invoke-PCOptiClaudeAnalysis -Question $q
    Write-Host "`n$($r.Summary)`n" -ForegroundColor Cyan
    foreach ($f in $r.Fixes) {
        Write-Host ("{0}. {1}  [{2}, risk {3}]" -f $f.Number, $f.Title, $f.Kind, $f.Risk) -ForegroundColor White
        Write-Host "   $($f.Why)"
        if ($f.Kind -eq 'powershell') { Write-Host "   Runs: $($f.Command)" -ForegroundColor DarkGray; Write-Host "   Undo: $($f.Undo)" -ForegroundColor DarkGray }
        if ($f.Kind -eq 'pcopti_tweak') { Write-Host "   Applies tweak: $($f.TweakId)" -ForegroundColor DarkGray }
        if ($f.Kind -eq 'manual') { Write-Host "   $($f.Steps)" -ForegroundColor DarkGray }
        if ($f.Blocked) { Write-Host "   BLOCKED by safety check: $($f.Blocked)" -ForegroundColor Red }
    }
    if (Read-YesNo 'Apply all of them now? (restore point first; manual and blocked ones are skipped)') {
        Show-Table (Invoke-PCOptiAllFixes -Analysis $r | Select-Object Result, Fix, Output)
        return
    }
    while ($true) {
        $n = Read-Host "`nNumber of a fix to run (Enter to finish)"
        if (-not $n) { break }
        $f = $r.Fixes | Where-Object { [string]$_.Number -eq $n } | Select-Object -First 1
        if (-not $f -or $f.Kind -eq 'manual' -or $f.Blocked) { Write-Host 'That one has to be done by hand or was blocked.'; continue }
        if (Read-YesNo "Run '$($f.Title)'?") {
            $res = Invoke-PCOptiFix -Fix $f
            Write-Host $res.Output -ForegroundColor $(if ($res.Ok) { 'Green' } else { 'Red' })
        }
    }
}

function Invoke-FrameGenMenu {
    $e = Get-PCOptiFrameGenEligibility
    Write-Host "$($e.Gpu): $($e.Reason)"
    Write-Host 'Never use the mod in online games with anti-cheat. A modified DLL can get your account banned.' -ForegroundColor Red
    Write-Host 'Looking for games that support DLSS Frame Generation...'
    $games = @(Get-PCOptiFrameGenGame)
    if (-not $games) { Write-Host 'No supported games found in your Steam/Epic libraries.'; return }
    for ($i = 0; $i -lt $games.Count; $i++) {
        $g = $games[$i]
        $tag = if ($g.AntiCheat) { "BLOCKED: anti-cheat ($($g.AntiCheat))" } elseif ($g.Installed) { 'installed' } else { '' }
        Write-Host ('  {0,2}. {1}  {2}' -f ($i + 1), $g.Game, $tag)
    }
    $n = Read-Host 'Game number (Enter to go back)'
    $k = 0
    if (-not [int]::TryParse($n, [ref]$k) -or $k -lt 1 -or $k -gt $games.Count) { return }
    $g = $games[$k - 1]
    if ($g.Installed) {
        if (Read-YesNo "Remove the mod from $($g.Game) and restore the original files?") { Uninstall-PCOptiFrameGenMod -GameFolder $g.Folder; Write-Host 'Removed.' -ForegroundColor Green }
        return
    }
    if ($g.AntiCheat) { Write-Host "PC-Opti won't install the mod in a game with anti-cheat." -ForegroundColor Red; return }
    Write-Host 'Download the main dlssg-to-fsr3 .zip from Nexus Mods (free account). Opening the page...'
    Open-PCOptiFrameGenDownload
    $zip = (Read-Host 'Full path to the downloaded .zip').Trim('"')
    if (-not $zip) { return }
    if (-not (Read-YesNo "Install into $($g.Game)? Only for single-player/offline play")) { return }
    $null = Install-PCOptiFrameGenMod -GameFolder $g.Folder -ArchivePath $zip
    Write-Host 'Installed. Start the game and turn on DLSS Frame Generation.' -ForegroundColor Green
}

function Invoke-UpscalerMenu {
    Write-Host 'Scanning your games for DLSS, FSR and XeSS files...'
    $rows = @(Get-PCOptiUpscalerUpdate)
    Show-Table ($rows | Select-Object Game, Kind, Version, Newest, UpdateAvailable, AntiCheat)
    $todo = @($rows | Where-Object UpdateAvailable)
    if (-not $todo) { Write-Host 'Nothing to update. (Add a newer signed DLL with Add-PCOptiUpscalerSource, then scan again.)'; return }
    if (Read-YesNo "Update $($todo.Count) file(s) to the newest signed versions on this PC? (originals are kept)") {
        foreach ($r in $todo) { try { Update-PCOptiUpscaler -Path $r.Path -SourcePath $r.NewestPath; Write-Host "Updated $($r.Game) $($r.Kind)" -ForegroundColor Green } catch { Write-Host "$($r.Game): $($_.Exception.Message)" -ForegroundColor Red } }
    }
}

function Invoke-FanMenu {
    $st = Get-PCOptiFanSetupStatus
    if (-not ($st.Library -and $st.PawnIO)) {
        Write-Host 'Setting up fan control: sensor library and signed PawnIO driver...'
        Write-Host (Install-PCOptiFanPrerequisite) -ForegroundColor Green
    }
    $r = @(Get-PCOptiSensorReading)
    Show-Table ($r | Select-Object Type, Hardware, Name, Value, Unit)
    if (-not @($r | Where-Object Type -eq 'Control')) { Write-Host 'No controllable fans found. Restart the PC once so the PawnIO driver loads; some boards are not supported.' -ForegroundColor Yellow; return }
    Write-Host 'The optimizer takes 10-20 minutes and the fans will get loud. Press Ctrl+C to stop; fans always go back to automatic control.'
    $cpuT = Read-Host 'CPU target temperature under load [80]'; if (-not $cpuT) { $cpuT = 80 }
    $gpuT = Read-Host 'GPU target temperature under load [75]'; if (-not $gpuT) { $gpuT = 75 }
    $load = if (Read-YesNo 'Use your game as the load instead of the built-in CPU stress? (start it first)') { 'Game' } else { 'Cpu' }
    if (-not (Read-YesNo 'Start the fan optimizer now?')) { return }
    Close-PCOptiHardware
    $rep = Invoke-PCOptiFanOptimizer -Load $load -CpuTarget ([double]$cpuT) -GpuTarget ([double]$gpuT)
    Write-Host (Format-PCOptiFanPlan -Report $rep) -ForegroundColor Green
    if ($rep.AutoApplied) { Write-Host 'Automatic fan control is ON: these curves now run in the background and at every boot.' -ForegroundColor Green }
    if ((Test-PCOptiClaudeKey) -and (Read-YesNo 'Ask Claude to review these results?')) { Write-Host (Invoke-PCOptiClaudeFanReview) -ForegroundColor Cyan }
}

function Invoke-AutoOptimizeMenu {
    Write-Host 'Optimizing: restore point, recommended tweaks, refresh rate, watcher, fan control, DNS and upscalers...'
    $rows = @(Invoke-PCOptiAutoOptimize)
    Show-Table ($rows | Select-Object Result, Step, Detail)
    if ($rows | Where-Object Result -eq 'Needs BIOS') {
        if (Read-YesNo 'Some fixes need the BIOS. Restart into the BIOS now? (save your work first)') { Restart-PCOptiToBios }
    }
}

function Show-HardwareBanner {
    $info = Get-PCOptiSystemInfo -Refresh
    Write-Host ('Detected: ' + (Get-PCOptiHardwareSummary -Info $info)) -ForegroundColor Cyan
    $off = @(Get-PCOptiFeatureSupport -Info $info | Where-Object Status -eq 'NotSupported')
    foreach ($f in $off) { Write-Host "  n/a  $($f.Feature): $($f.Why)" -ForegroundColor DarkGray }
}

if ($Gui) { Show-PCOptiGui; return }
if ($Health) { Invoke-HealthMenu; return }
if ($Network) { Invoke-NetworkMenu; return }

try { Show-HardwareBanner } catch { Write-Host "Couldn't read all hardware details: $($_.Exception.Message)" }
$fgNa = -not (Test-PCOptiFeature -Id 'FrameGenMod')
while ($true) {
    Write-Host ''
    Write-Host '================ PC-Opti ================' -ForegroundColor Magenta
    Write-Host '  O. OPTIMIZE EVERYTHING (applies all automatic fixes)' -ForegroundColor Yellow
    if ($DryRun) { Write-Host '      DRY RUN - tweaks are only previewed' -ForegroundColor Yellow }
    Write-Host '  1. Health check'
    Write-Host '  2. Apply recommended tweaks'
    Write-Host '  3. Choose tweaks'
    Write-Host '  4. Benchmark a game'
    Write-Host '  5. Game profiles and watcher'
    Write-Host '  6. Network check'
    Write-Host '  7. Ask Claude'
    Write-Host '  8. Clean temp files'
    Write-Host '  9. Show startup programs'
    Write-Host ('  F. Frame generation mod (RTX 20/30)' + $(if ($fgNa) { '  [not available on this PC]' } else { '' })) -ForegroundColor $(if ($fgNa) { 'DarkGray' } else { 'Gray' })
    Write-Host '  C. Cooling: fan optimizer'
    Write-Host '  U. Upscaler updater (DLSS/FSR/XeSS)'
    Write-Host '  R. Revert everything PC-Opti changed'
    Write-Host '  G. Open the window'
    Write-Host '  Q. Quit'
    try {
        switch ((Read-Host 'Choose').Trim().ToUpper()) {
            '1' { Invoke-HealthMenu }
            '2' { Invoke-WithRestorePoint -Ids @(Get-PCOptiTweak | Where-Object { $_.Recommended -and (Get-PCOptiTweakSupport -Tweak $_).Supported } | ForEach-Object Id) }
            '3' { Invoke-ChooseTweaks }
            '4' { Invoke-BenchmarkMenu }
            '5' { Invoke-ProfileMenu }
            '6' { Invoke-NetworkMenu }
            '7' { Invoke-ClaudeMenu }
            '8' { if (Read-YesNo 'Delete temporary files? Files in use are skipped.') { $t = Clear-PCOptiTemp -DryRun:$DryRun; Write-Host "Freed about $($t.FreedMB) MB." } }
            '9' { Show-Table (Get-PCOptiStartupItem); Write-Host 'Turn off what you do not need in Task Manager > Startup apps.' }
            'O' { Invoke-AutoOptimizeMenu }
            'F' { if ($fgNa) { Write-Host "Not available on this PC: $((Get-PCOptiFeature -Id 'FrameGenMod').Why)" } else { Invoke-FrameGenMenu } }
            'C' { Invoke-FanMenu }
            'U' { Invoke-UpscalerMenu }
            'R' { if (Read-YesNo 'Put back every setting PC-Opti changed?') { Show-Table (Undo-PCOptiTweak -DryRun:$DryRun); Write-Host 'Restart to finish.' } }
            'G' { Show-PCOptiGui }
            'Q' { return }
            default { Write-Host 'Pick a number or letter from the menu.' }
        }
    }
    catch {
        Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
        Write-PCOptiLog "menu: $($_.Exception.Message)" -File 'errors.log'
    }
}
