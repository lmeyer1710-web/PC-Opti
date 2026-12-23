# Measures what Lathe costs while it sits idle: the app plus every process it started (the web view),
# and fails when it is over the ceiling. Run on Windows against a running app:
#   scripts/idle-cost.ps1 -RootPid <pid>
# The same sums as "What Lathe uses" in Settings. The ceilings here are looser than the in-app budget
# (600 MB, 2% of one core) because a shared CI runner is slower and noisier than a PC; tighten them once
# a few CI runs and Louis's PC have given real numbers. First CI run (this script's own PR): 9 processes,
# 480 MB, 1% of one core; a later run on the same code measured 481 MB and 4%, so the CPU ceiling is 10%.
param(
  [Parameter(Mandatory)][int]$RootPid,
  [int]$SettleSeconds = 25,
  [int]$MeasureSeconds = 30,
  [int]$MemoryMb = 750,
  [double]$CpuPercent = 10
)
$ErrorActionPreference = 'Stop'

function Get-Family([int]$Root) {
  $all = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate)
  $made = @{}
  foreach ($p in $all) { $made[[int]$p.ProcessId] = $p.CreationDate }
  $ids = New-Object 'System.Collections.Generic.HashSet[int]'
  [void]$ids.Add($Root)
  do {
    $grew = $false
    foreach ($p in $all) {
      $parent = [int]$p.ParentProcessId
      if (-not $ids.Contains($parent) -or $ids.Contains([int]$p.ProcessId)) { continue }
      # Windows reuses process ids: a process whose recorded parent died and whose id was handed to someone
      # else points at the wrong tree. A real child is never older than its parent.
      if ($p.CreationDate -and $made[$parent] -and $p.CreationDate -lt $made[$parent]) { continue }
      # And nothing that started before the app itself can be part of it.
      if ($p.CreationDate -and $made[$Root] -and $p.CreationDate -lt $made[$Root]) { continue }
      [void]$ids.Add([int]$p.ProcessId); $grew = $true
    }
  } while ($grew)
  $ids
}

function Read-Cost([int]$Root) {
  $mem = 0.0; $cpu = 0.0; $n = 0
  foreach ($id in (Get-Family $Root)) {
    $p = Get-Process -Id $id -ErrorAction SilentlyContinue
    if (-not $p) { continue }
    try { $c = $p.TotalProcessorTime.TotalMilliseconds } catch { continue }  # protected or just exited
    $n++; $mem += $p.WorkingSet64; $cpu += $c
  }
  [pscustomobject]@{ Count = $n; MemoryMb = [math]::Round($mem / 1MB); CpuMs = $cpu }
}

if (-not (Get-Process -Id $RootPid -ErrorAction SilentlyContinue)) { throw "Process $RootPid is not running" }
Start-Sleep -Seconds $SettleSeconds
$a = Read-Cost $RootPid
$clock = [Diagnostics.Stopwatch]::StartNew()
# Memory is the median of readings taken every 5 s across the window, so one moment when the web view
# is busy (same code measured 538 MB in one run and 844 MB in another) does not decide the result.
$memReadings = @($a.MemoryMb)
$b = $a
while ($clock.Elapsed.TotalSeconds -lt $MeasureSeconds) {
  Start-Sleep -Seconds ([math]::Min(5, [math]::Max(1, $MeasureSeconds - [int]$clock.Elapsed.TotalSeconds)))
  $b = Read-Cost $RootPid
  $memReadings += $b.MemoryMb
}
$elapsedMs = $clock.Elapsed.TotalMilliseconds
$cpu = [math]::Max(0, ($b.CpuMs - $a.CpuMs) * 100.0 / $elapsedMs)
$sorted = @($memReadings | Sort-Object)
$mem = $sorted[[int][math]::Floor(($sorted.Count - 1) / 2)]
$peak = $sorted[-1]
$line = "Idle cost over $MeasureSeconds s after $SettleSeconds s settling: $($b.Count) processes, $mem MB, $([math]::Round($cpu, 2))% of one core (ceilings $MemoryMb MB, $CpuPercent%; median of $($sorted.Count) readings, peak $peak MB)"
Write-Host $line
$short = $b.Count -lt 2
if ($short) { $line += " (WARNING: only $($b.Count) process found, the web view may not have started, so this figure is too low to trust)" }
if ($env:GITHUB_STEP_SUMMARY) { Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value "### Lathe idle cost`n$line" }
if ($short) { Write-Warning "Expected the app and its web view processes, found $($b.Count): the figure may be too low" }
if ($mem -gt $MemoryMb) { throw "Over the memory ceiling: $mem MB > $MemoryMb MB" }
if ($cpu -gt $CpuPercent) { throw "Over the CPU ceiling: $([math]::Round($cpu, 2))% > $CpuPercent%" }
