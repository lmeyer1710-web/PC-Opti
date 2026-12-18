# Video benchmarking: records the screen during a benchmark run and builds a
# side-by-side before/after video with a live FPS counter on each half.
# Uses FFmpeg (installed automatically). On NVIDIA GPUs the capture is encoded on the
# GPU's video encoder (NVENC), so recording costs only a few percent of FPS; record
# both the before and after runs so the comparison stays fair.

function Find-PCOptiFfmpeg {
    if ($env:PCOPTI_FFMPEG -and (Test-Path $env:PCOPTI_FFMPEG)) { return $env:PCOPTI_FFMPEG }
    $tools = Get-PCOptiPath 'tools'
    $own = Get-ChildItem $tools -Recurse -Filter ffmpeg.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($own) { return $own.FullName }
    $cmd = Get-Command ffmpeg.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $wg = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages') -Recurse -Filter ffmpeg.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($wg) { return $wg.FullName }
    return $null
}

# Installs FFmpeg with winget (Gyan.FFmpeg), or else the official BtbN Windows build from GitHub.
function Install-PCOptiFfmpeg {
    [CmdletBinding()]
    param()
    $have = Find-PCOptiFfmpeg
    if ($have) { return $have }
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        $null = & $winget.Source install --id Gyan.FFmpeg --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
        $have = Find-PCOptiFfmpeg
        if ($have) { Write-PCOptiLog 'FFmpeg installed with winget'; return $have }
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/BtbN/FFmpeg-Builds/releases/latest' -Headers @{ 'User-Agent' = 'PCOpti' }
    $asset = $rel.assets | Where-Object { $_.name -match '^ffmpeg-master-latest-win64-gpl\.zip$' } | Select-Object -First 1
    if (-not $asset) { throw "Couldn't find the FFmpeg Windows download." }
    $dest = Join-Path (Get-PCOptiPath 'tools') 'ffmpeg'
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    $zip = Join-Path $dest 'ffmpeg.zip'
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing -Headers @{ 'User-Agent' = 'PCOpti' }
    Expand-Archive -Path $zip -DestinationPath $dest -Force
    Remove-Item $zip -Force
    $have = Find-PCOptiFfmpeg
    if (-not $have) { throw 'FFmpeg download did not contain ffmpeg.exe.' }
    Write-PCOptiLog 'FFmpeg installed from GitHub'
    return $have
}

function Get-PCOptiVideoEncoder {
    param([Parameter(Mandatory)][string]$Ffmpeg)
    $enc = (& $Ffmpeg -hide_banner -encoders 2>$null) | Out-String
    if ($enc -match 'h264_nvenc') { return 'nvenc' }
    return 'x264'
}

# Pure function: FFmpeg arguments for a capture of the main display.
function Get-PCOptiRecordArgs {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][int]$Seconds, [ValidateSet('nvenc', 'x264')][string]$Encoder = 'nvenc', [int]$Fps = 60)
    $common = @('-y', '-hide_banner', '-loglevel', 'error', '-f', 'lavfi')
    if ($Encoder -eq 'nvenc') {
        # Desktop Duplication frames stay on the GPU and go straight to NVENC.
        return $common + @('-i', "ddagrab=output_idx=0:framerate=$Fps", '-t', $Seconds, '-c:v', 'h264_nvenc', '-preset', 'p4', '-cq', '23', "`"$Path`"")
    }
    return $common + @('-i', "ddagrab=output_idx=0:framerate=$Fps,hwdownload,format=bgra", '-t', $Seconds, '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', '23', '-pix_fmt', 'yuv420p', "`"$Path`"")
}

function Start-PCOptiScreenRecording {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][int]$Seconds)
    $ff = Install-PCOptiFfmpeg
    $enc = Get-PCOptiVideoEncoder -Ffmpeg $ff
    $p = Start-Process -FilePath $ff -ArgumentList (Get-PCOptiRecordArgs -Path $Path -Seconds $Seconds -Encoder $enc) -PassThru -WindowStyle Hidden
    return [pscustomobject]@{ Process = $p; Path = $Path; Seconds = $Seconds }
}

function Wait-PCOptiScreenRecording {
    param([Parameter(Mandatory)]$Recording)
    if (-not $Recording.Process.WaitForExit(($Recording.Seconds + 30) * 1000)) { $Recording.Process.Kill() }
    if (-not (Test-Path $Recording.Path)) { Write-PCOptiLog "screen recording failed (exit $($Recording.Process.ExitCode))" -File 'errors.log' }
}

# Pure function: drawtext-safe text (no quotes, colons, commas or backslashes).
function ConvertTo-PCOptiOverlayText {
    param([string]$Text)
    return (($Text -replace "[':,\\;\[\]=]", ' ') -replace '\s+', ' ').Trim()
}

# Pure function: FFmpeg filter graph for the side-by-side comparison.
function New-PCOptiComparisonFilter {
    param(
        [Parameter(Mandatory)]$Before, [Parameter(Mandatory)]$After,
        [string]$Font = 'font.ttf', [int]$Width = 960, [int]$Height = 540, [int]$MaxSeconds = 70   # keeps the FFmpeg command under Windows' 32K limit
    )
    $half = {
        param($run, $inputIndex, $title, $tag)
        $t = ConvertTo-PCOptiOverlayText "$title  $($run.Label)"
        $stats = ConvertTo-PCOptiOverlayText ("avg {0} FPS   1% low {1} FPS" -f $run.AvgFps, $run.Low1Fps)
        $f = "[$inputIndex`:v]scale=${Width}:${Height}:force_original_aspect_ratio=decrease,pad=${Width}:${Height}:(ow-iw)/2:(oh-ih)/2,setsar=1"
        $f += ",drawbox=x=0:y=0:w=iw:h=86:color=black@0.55:t=fill"
        $f += ",drawtext=fontfile=${Font}:expansion=none:text='$t':x=14:y=10:fontsize=26:fontcolor=white"
        $f += ",drawtext=fontfile=${Font}:expansion=none:text='$stats':x=14:y=46:fontsize=22:fontcolor=0xFFD54F"
        $offset = [double]$(if ($run.PSObject.Properties.Name -contains 'VideoOffset') { $run.VideoOffset } else { 1 })
        $timeline = @($run.FpsTimeline) | Select-Object -First $MaxSeconds
        for ($i = 0; $i -lt $timeline.Count; $i++) {
            $a = $offset + $i; $b = $a + 1
            $f += ",drawtext=fontfile=${Font}:expansion=none:text='$($timeline[$i]) FPS':x=w-tw-16:y=h-th-16:fontsize=40:fontcolor=white:box=1:boxcolor=black@0.55:boxborderw=8:enable='between(t,$a,$b)'"
        }
        return "$f[$tag]"
    }
    $graph = (& $half $Before 0 'BEFORE' 'a') + ';' + (& $half $After 1 'AFTER' 'b') + ';[a][b]hstack=inputs=2[v]'
    return $graph
}

function New-PCOptiComparisonVideo {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Before, [Parameter(Mandatory)]$After, [switch]$Open)
    foreach ($r in $Before, $After) {
        if (-not ($r.PSObject.Properties.Name -contains 'Video') -or -not $r.Video -or -not (Test-Path $r.Video)) { throw "Run '$($r.Label)' has no video. Record both runs with 'Record video' turned on." }
    }
    $ff = Install-PCOptiFfmpeg
    $enc = Get-PCOptiVideoEncoder -Ffmpeg $ff
    $work = Join-Path ([IO.Path]::GetTempPath()) ("pcopti-cmp-{0}" -f [guid]::NewGuid())
    New-Item -ItemType Directory -Path $work -Force | Out-Null
    try {
        $font = Join-Path $env:windir 'Fonts\segoeui.ttf'
        if (-not (Test-Path $font)) { $font = Join-Path $env:windir 'Fonts\arial.ttf' }
        Copy-Item $font (Join-Path $work 'font.ttf')
        $outDir = Get-PCOptiPath 'comparisons'
        if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
        $out = Join-Path $outDir ("{0}-{1}-vs-{2}.mp4" -f $Before.Game, ($Before.Label -replace '[^\w\-]', '_'), ($After.Label -replace '[^\w\-]', '_'))
        $filter = New-PCOptiComparisonFilter -Before $Before -After $After
        $codec = if ($enc -eq 'nvenc') { @('-c:v', 'h264_nvenc', '-preset', 'p5', '-cq', '23') } else { @('-c:v', 'libx264', '-preset', 'veryfast', '-crf', '23') }
        $ffArgs = @('-y', '-hide_banner', '-loglevel', 'error', '-i', "`"$($Before.Video)`"", '-i', "`"$($After.Video)`"",
            '-filter_complex', "`"$filter`"", '-map', '[v]') + $codec + @('-pix_fmt', 'yuv420p', '-shortest', "`"$out`"")
        $p = Start-Process -FilePath $ff -ArgumentList $ffArgs -WorkingDirectory $work -PassThru -WindowStyle Hidden -Wait
        if ($p.ExitCode -ne 0 -or -not (Test-Path $out)) { throw "FFmpeg could not build the comparison video (exit $($p.ExitCode))." }
        Write-PCOptiLog "comparison video: $out"
        if ($Open) { Invoke-Item $out }
        return $out
    }
    finally { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
}
