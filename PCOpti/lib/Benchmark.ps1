# Frame-time benchmarking with Intel's PresentMon (https://github.com/GameTechDev/PresentMon).

function Find-PCOptiPresentMon {
    if ($env:PCOPTI_PRESENTMON -and (Test-Path $env:PCOPTI_PRESENTMON)) { return $env:PCOPTI_PRESENTMON }
    $tools = Get-PCOptiPath 'tools'
    if (Test-Path $tools) {
        $exe = Get-ChildItem $tools -Filter 'PresentMon*.exe' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($exe) { return $exe.FullName }
    }
    $cmd = Get-Command 'PresentMon*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

# Downloads the latest console PresentMon from its official GitHub releases and
# refuses it unless it carries a valid Intel signature.
function Install-PCOptiPresentMon {
    [CmdletBinding()]
    param()
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/GameTechDev/PresentMon/releases/latest' -Headers @{ 'User-Agent' = 'PCOpti' }
    $asset = $rel.assets | Where-Object { $_.name -match '^PresentMon-[\d\.]+-x64\.exe$' } | Select-Object -First 1
    if (-not $asset) { throw "Couldn't find the PresentMon console download in release $($rel.tag_name)." }
    $tools = Get-PCOptiPath 'tools'
    if (-not (Test-Path $tools)) { New-Item -ItemType Directory -Path $tools -Force | Out-Null }
    $dest = Join-Path $tools $asset.name
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $dest -UseBasicParsing -Headers @{ 'User-Agent' = 'PCOpti' }
    $sig = Get-AuthenticodeSignature -FilePath $dest
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Intel') {
        Remove-Item $dest -Force
        throw "The downloaded PresentMon wasn't validly signed by Intel ($($sig.Status)), so it was deleted."
    }
    Write-PCOptiLog "installed $($asset.name)"
    return $dest
}

# Rows of a PresentMon CSV for the busiest swap chain (the game's main window).
function Import-PCOptiPresentMonRow {
    param([Parameter(Mandatory)][string]$Path)
    $rows = @(Import-Csv -Path $Path)
    if ($rows.Count -eq 0) { return @() }
    if ($rows[0].PSObject.Properties.Name -contains 'SwapChainAddress') {
        $rows = @(($rows | Group-Object SwapChainAddress | Sort-Object Count -Descending | Select-Object -First 1).Group)
    }
    return $rows
}

function ConvertTo-PCOptiNumberList {
    param([object[]]$Rows, [string[]]$Columns)
    if (-not $Rows) { return [double[]]@() }
    $names = $Rows[0].PSObject.Properties.Name
    $col = $Columns | Where-Object { $names -contains $_ } | Select-Object -First 1
    if (-not $col) { return $null }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $vals = foreach ($r in $Rows) {
        $v = 0.0
        if ([double]::TryParse([string]$r.$col, [Globalization.NumberStyles]::Float, $inv, [ref]$v) -and $v -gt 0) { $v }
    }
    return [double[]]@($vals)
}

# Frame times (ms) for the busiest swap chain.
function ConvertFrom-PCOptiPresentMonCsv {
    param([Parameter(Mandatory)][string]$Path)
    $rows = @(Import-PCOptiPresentMonRow -Path $Path)
    if ($rows.Count -eq 0) { return @() }
    $t = ConvertTo-PCOptiNumberList -Rows $rows -Columns @('MsBetweenPresents', 'msBetweenPresents', 'FrameTime')
    if ($null -eq $t) { throw "Unrecognized PresentMon CSV (no MsBetweenPresents or FrameTime column)." }
    return $t
}

# Median latencies (ms) when PresentMon recorded them; $null when not available.
function ConvertFrom-PCOptiPresentMonLatency {
    param([Parameter(Mandatory)][string]$Path)
    $rows = @(Import-PCOptiPresentMonRow -Path $Path)
    $med = {
        param($cols)
        $v = ConvertTo-PCOptiNumberList -Rows $rows -Columns $cols
        if ($null -eq $v -or $v.Count -lt 10) { return $null }
        return [math]::Round((Get-PCOptiPercentile -Values $v -Percentile 50), 1)
    }
    [pscustomobject]@{
        DisplayMs = (& $med @('DisplayLatency', 'MsUntilDisplayed', 'msUntilDisplayed'))
        PcMs      = (& $med @('MsPCLatency', 'PCLatency'))
        InputMs   = (& $med @('AllInputToPhotonLatency', 'MsAllInputToPhotonLatency', 'ClickToPhotonLatency', 'MsClickToPhotonLatency'))
    }
}

# Frames counted in each second of the capture (for graphs and video overlays).
function Get-PCOptiFpsTimeline {
    param([Parameter(Mandatory)][AllowEmptyCollection()][double[]]$FrameTimes)
    $out = New-Object System.Collections.Generic.List[int]
    $elapsed = 0.0; $count = 0; $second = 1
    foreach ($ft in $FrameTimes) {
        $elapsed += $ft
        while ($elapsed -gt $second * 1000) { $out.Add($count); $count = 0; $second++ }
        $count++
    }
    return [int[]]$out.ToArray()
}

# Average FPS plus 1% and 0.1% lows (FPS at the 99th / 99.9th percentile frame time).
function Measure-PCOptiFrameTime {
    param([Parameter(Mandatory)][AllowEmptyCollection()][double[]]$FrameTimes)
    if ($FrameTimes.Count -lt 10) { throw "Only $($FrameTimes.Count) frames were captured. Was the game running and in focus?" }
    $total = ($FrameTimes | Measure-Object -Sum).Sum
    $median = Get-PCOptiPercentile -Values $FrameTimes -Percentile 50
    $p99 = Get-PCOptiPercentile -Values $FrameTimes -Percentile 99
    $p999 = Get-PCOptiPercentile -Values $FrameTimes -Percentile 99.9
    $stutters = @($FrameTimes | Where-Object { $_ -gt (2 * $median) }).Count
    [pscustomobject]@{
        Frames      = $FrameTimes.Count
        Seconds     = [math]::Round($total / 1000, 1)
        AvgFps      = [math]::Round(1000 * $FrameTimes.Count / $total, 1)
        Low1Fps     = [math]::Round(1000 / $p99, 1)
        Low01Fps    = [math]::Round(1000 / $p999, 1)
        AvgFrameMs  = [math]::Round($total / $FrameTimes.Count, 2)
        P99FrameMs  = [math]::Round($p99, 2)
        Stutters    = $stutters
    }
}

function Invoke-PCOptiBenchmark {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProcessName,
        [int]$Seconds = 60,
        [string]$Label = 'run',
        [switch]$RecordVideo
    )
    $name = $ProcessName -replace '\.exe$', ''
    if (-not (Get-Process -Name $name -ErrorAction SilentlyContinue)) { throw "$name isn't running. Start the game first." }
    $pm = Find-PCOptiPresentMon
    if (-not $pm) { throw 'PresentMon is not installed. Run Install-PCOptiPresentMon (or option "Install PresentMon") first.' }

    $csv = Join-Path ([IO.Path]::GetTempPath()) ("pcopti-{0}.csv" -f [guid]::NewGuid())
    $pmArgs = @('--process_name', "$name.exe", '--output_file', "`"$csv`"", '--timed', $Seconds,
        '--terminate_after_timed', '--stop_existing_session', '--no_console_stats')
    $stamp = '{0:yyyyMMdd-HHmmss}-{1}' -f (Get-Date), ($Label -replace '[^\w\-]', '_')
    $dir = Get-PCOptiPath "benchmarks\$name"
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $video = $null; $rec = $null
    if ($RecordVideo) {
        $video = Join-Path $dir "$stamp.mp4"
        $rec = Start-PCOptiScreenRecording -Path $video -Seconds ($Seconds + 3)
        Start-Sleep -Seconds 1    # PresentMon starts 1 s into the video (VideoOffset)
    }
    $p = Start-Process -FilePath $pm -ArgumentList $pmArgs -PassThru -WindowStyle Hidden
    if (-not $p.WaitForExit(($Seconds + 30) * 1000)) { $p.Kill(); throw 'PresentMon did not finish in time.' }
    if ($rec) { Wait-PCOptiScreenRecording -Recording $rec }
    if (-not (Test-Path $csv)) { throw "PresentMon didn't write any data (exit code $($p.ExitCode)). It needs admin rights." }

    try {
        $frameTimes = ConvertFrom-PCOptiPresentMonCsv -Path $csv
        $stats = Measure-PCOptiFrameTime -FrameTimes $frameTimes
        $lat = ConvertFrom-PCOptiPresentMonLatency -Path $csv
    }
    finally { Remove-Item $csv -Force -ErrorAction SilentlyContinue }

    $plan = Get-PCOptiActiveScheme
    $run = [pscustomobject]@{
        Game = $name; Label = $Label; Timestamp = (Get-Date).ToString('s')
        AvgFps = $stats.AvgFps; Low1Fps = $stats.Low1Fps; Low01Fps = $stats.Low01Fps
        AvgFrameMs = $stats.AvgFrameMs; P99FrameMs = $stats.P99FrameMs; Stutters = $stats.Stutters
        Frames = $stats.Frames; Seconds = $stats.Seconds
        DisplayLatencyMs = $lat.DisplayMs; PcLatencyMs = $lat.PcMs; InputLatencyMs = $lat.InputMs
        FpsTimeline = @(Get-PCOptiFpsTimeline -FrameTimes $frameTimes)
        Video = $(if ($video -and (Test-Path $video)) { $video } else { $null }); VideoOffset = 1
        PowerPlan = $(if ($plan) { $plan.Name } else { '' })
        ActiveTweaks = (@(Get-PCOptiTweakStatus | Where-Object Active | ForEach-Object Id) -join ',')
    }
    $file = Join-Path $dir "$stamp.json"
    Write-PCOptiJson -Path $file -InputObject $run
    Write-PCOptiLog "benchmark $name '$Label': $($run.AvgFps) avg / $($run.Low1Fps) 1% low"
    return $run
}

function Get-PCOptiBenchmark {
    param([string]$ProcessName)
    $root = Get-PCOptiPath 'benchmarks'
    if (-not (Test-Path $root)) { return @() }
    $dirs = if ($ProcessName) { @(Join-Path $root ($ProcessName -replace '\.exe$', '')) } else { @(Get-ChildItem $root -Directory | ForEach-Object FullName) }
    $runs = foreach ($d in $dirs) {
        if (Test-Path $d) { Get-ChildItem $d -Filter *.json | ForEach-Object { $o = Get-Content $_.FullName -Raw | ConvertFrom-Json; $o | Add-Member -Force Run $_.BaseName; $o } }
    }
    return @($runs | Sort-Object Game, Timestamp)
}

# Each run compared with the baseline: the run labelled "baseline", or else the first run.
function Compare-PCOptiBenchmark {
    param([Parameter(Mandatory)][string]$ProcessName)
    $runs = @(Get-PCOptiBenchmark -ProcessName $ProcessName)
    if ($runs.Count -eq 0) { return @() }
    $base = $runs | Where-Object { $_.Label -eq 'baseline' } | Select-Object -Last 1
    if (-not $base) { $base = $runs[0] }
    $pct = { param($new, $old) if ($old -gt 0) { '{0:+0.0;-0.0;0.0}%' -f (100 * ($new - $old) / $old) } else { '' } }
    foreach ($r in $runs) {
        [pscustomobject]@{
            Run = $r.Run; When = ([datetime]$r.Timestamp).ToString('MM-dd HH:mm'); Label = $r.Label
            AvgFps = $r.AvgFps; 'vs base' = (& $pct $r.AvgFps $base.AvgFps)
            Low1Fps = $r.Low1Fps; '1% vs base' = (& $pct $r.Low1Fps $base.Low1Fps)
            Stutters = $r.Stutters
            'Latency ms' = $(if ($r.PSObject.Properties.Name -contains 'PcLatencyMs' -and $r.PcLatencyMs) { $r.PcLatencyMs } elseif ($r.PSObject.Properties.Name -contains 'DisplayLatencyMs' -and $r.DisplayLatencyMs) { $r.DisplayLatencyMs } else { '' })
            Video = $(if ($r.PSObject.Properties.Name -contains 'Video' -and $r.Video) { 'yes' } else { '' })
            Tweaks = $r.ActiveTweaks
        }
    }
}
