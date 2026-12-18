# "Optimize everything": applies every fix PC-Opti can make by itself, then lists what
# only the BIOS or the user can do (with a one-click restart into the BIOS).

function Invoke-PCOptiAutoOptimize {
    [CmdletBinding()]
    param([switch]$SkipNetwork, [switch]$SkipUpscalers)
    $rows = New-Object System.Collections.Generic.List[object]
    $add = { param($step, $result, $detail) $rows.Add([pscustomobject]@{ Step = $step; Result = $result; Detail = $detail }) }
    $progress = Get-PCOptiPath 'auto-progress.txt'
    $say = { param($m) Set-Content -Path $progress -Value $m }

    & $say 'Creating a restore point...'
    $rp = New-PCOptiRestorePoint -Description 'PCOpti - before Optimize everything'
    & $add 'Restore point' $(if ($rp.Ok) { 'Done' } else { 'Skipped' }) $rp.Message

    & $say 'Applying recommended tweaks...'
    $ids = @(Get-PCOptiTweak | Where-Object { $_.Recommended -and (Get-PCOptiTweakSupport -Tweak $_).Supported } | ForEach-Object Id)
    foreach ($r in (Invoke-PCOptiTweak -Id $ids)) { & $add "Tweak: $($r.Desc)" $r.Result $r.Message }

    & $say 'Checking refresh rates...'
    try {
        $rr = @(Set-PCOptiBestRefreshRate)
        if ($rr) { foreach ($r in $rr) { & $add 'Monitor refresh rate' $r.Result "$($r.Display): $($r.From) Hz -> $($r.To) Hz" } }
        else { & $add 'Monitor refresh rate' 'Already best' 'Every display runs at its highest refresh rate.' }
    }
    catch { & $add 'Monitor refresh rate' 'Failed' $_.Exception.Message }

    if (@(Get-PCOptiProfile).Count -gt 0) {
        $w = Get-PCOptiWatcherStatus
        if (-not $w.Installed) {
            try { Install-PCOptiWatcher -EntryScript $script:PCOptiEntryScript; & $add 'Game profile watcher' 'Done' 'Starts with Windows and applies your game profiles automatically.' }
            catch { & $add 'Game profile watcher' 'Failed' $_.Exception.Message }
        }
        else { & $add 'Game profile watcher' 'Already on' '' }
    }

    $fan = Get-PCOptiFanServiceStatus
    if (Test-Path (Get-PCOptiPath 'fan-auto-off')) { & $add 'Automatic fan control' 'Left off' 'You turned it off on the Fans tab; run the fan optimizer to turn it back on.' }
    elseif ((Get-PCOptiFanPlanReport) -and -not $fan.Installed) {
        try { Install-PCOptiFanService; & $add 'Automatic fan control' 'Done' 'Your fan plan now runs automatically.' }
        catch { & $add 'Automatic fan control' 'Failed' $_.Exception.Message }
    }
    elseif (-not (Get-PCOptiFanPlanReport)) { & $add 'Automatic fan control' 'Needs the fan test' 'Run the fan optimizer once (Fans tab, about 15 minutes); it then applies itself.' }

    if (-not $SkipNetwork) {
        & $say 'Testing your network (about 30 seconds)...'
        try {
            $n = Test-PCOptiNetwork
            if ($n.Recommendation -and -not (Test-Path (Get-PCOptiPath 'network-state.json'))) {
                $pair = Set-PCOptiDns -Server $n.Recommendation
                & $add 'DNS' 'Done' "Switched to $($pair -join ', ') (faster lookups; restore any time on the Network tab)."
            }
            else { & $add 'DNS' 'Already good' '' }
            foreach ($f in ($n.Findings | Where-Object { $_.Status -in 'Warn', 'Problem' })) { & $add "Network: $($f.Check)" 'Needs you' "$($f.Detail) $($f.Fix)" }
        }
        catch { & $add 'Network' 'Failed' $_.Exception.Message }
    }

    if (-not $SkipUpscalers) {
        & $say 'Updating DLSS/FSR/XeSS in your games...'
        try {
            $todo = @(Get-PCOptiUpscalerUpdate | Where-Object UpdateAvailable)
            foreach ($u in $todo) {
                try { Update-PCOptiUpscaler -Path $u.Path -SourcePath $u.NewestPath; & $add "Upscaler: $($u.Game)" 'Done' "$($u.Kind) $($u.Version) -> $($u.Newest)" }
                catch { & $add "Upscaler: $($u.Game)" 'Failed' $_.Exception.Message }
            }
            if (-not $todo) { & $add 'Upscalers' 'Already newest' 'No newer signed versions on this PC (games with anti-cheat are never changed).' }
        }
        catch { & $add 'Upscalers' 'Failed' $_.Exception.Message }
    }

    & $say 'Checking what is left...'
    $health = @(Get-PCOptiHealth)
    foreach ($f in ($health | Where-Object { $_.Status -in 'Problem', 'Warn' })) {
        $bios = ($f.Check -match 'RAM speed|Resizable BAR') -or ($f.Fix -match 'BIOS')
        & $add "$($f.Area): $($f.Check)" $(if ($bios) { 'Needs BIOS' } else { 'Needs you' }) "$($f.Detail) $($f.Fix)"
    }
    Remove-Item $progress -ErrorAction SilentlyContinue
    Write-PCOptiLog "optimize everything: $($rows.Count) steps"
    return $rows.ToArray()
}
