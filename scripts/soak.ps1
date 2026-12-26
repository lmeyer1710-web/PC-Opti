# Memory soak: watches the running app and everything it started for a long time and says whether memory keeps
# climbing. Run on Windows against a running app (CI: the "Soak" workflow, started by hand):
#   scripts/soak.ps1 -RootPid <pid> -Minutes 30
# It reads the same family and the same sums as idle-cost.ps1 (the processes the app started, working set),
# every 30 s. The first WarmupMinutes are ignored (caches fill, the web view settles). It then compares the
# median of the first 5 minutes after warm-up with the median of the last 5 minutes. Growth above GrowthMb
# fails the run; the table of readings goes to the job summary either way.
param(
  [Parameter(Mandatory)][int]$RootPid,
  [int]$Minutes = 30,
  [int]$IntervalSeconds = 30,
  [int]$WarmupMinutes = 5,
  [int]$GrowthMb = 100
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
      if ($p.CreationDate -and $made[$parent] -and $p.CreationDate -lt $made[$parent]) { continue }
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
    try { $c = $p.TotalProcessorTime.TotalMilliseconds } catch { continue }
    $n++; $mem += $p.WorkingSet64; $cpu += $c
  }
  [pscustomobject]@{ Count = $n; MemoryMb = [math]::Round($mem / 1MB); CpuMs = $cpu }
}

function Get-Median($xs) { $s = @($xs | Sort-Object); $s[[int][math]::Floor(($s.Count - 1) / 2)] }

if (-not (Get-Process -Id $RootPid -ErrorAction SilentlyContinue)) { throw "Process $RootPid is not running" }
$clock = [Diagnostics.Stopwatch]::StartNew()
$rows = @()
$first = Read-Cost $RootPid
$prev = $first; $prevAt = 0.0
while ($clock.Elapsed.TotalMinutes -lt $Minutes) {
  Start-Sleep -Seconds $IntervalSeconds
  $app = Get-Process -Id $RootPid -ErrorAction SilentlyContinue
  if (-not $app) { throw "The app exited after $([math]::Round($clock.Elapsed.TotalMinutes, 1)) minutes" }
  $now = Read-Cost $RootPid
  $at = $clock.Elapsed.TotalMilliseconds
  $cpu = [math]::Max(0, ($now.CpuMs - $prev.CpuMs) * 100.0 / ($at - $prevAt))
  $rows += [pscustomobject]@{ Minute = [math]::Round($at / 60000, 1); Processes = $now.Count; MemoryMb = $now.MemoryMb; CpuPercent = [math]::Round($cpu, 1) }
  $prev = $now; $prevAt = $at
}

$early = @($rows | Where-Object { $_.Minute -gt $WarmupMinutes -and $_.Minute -le ($WarmupMinutes + 5) } | ForEach-Object { $_.MemoryMb })
$late = @($rows | Where-Object { $_.Minute -gt ($Minutes - 5) } | ForEach-Object { $_.MemoryMb })
if ($early.Count -lt 3 -or $late.Count -lt 3) { throw "Too few readings to compare ($($early.Count) early, $($late.Count) late); run for at least $($WarmupMinutes + 10) minutes" }
$a = Get-Median $early; $b = Get-Median $late
$growth = $b - $a
$summary = "Soak $Minutes min, readings every $IntervalSeconds s: memory $a MB (minutes $WarmupMinutes to $($WarmupMinutes + 5)) to $b MB (last 5 minutes), growth $growth MB (limit $GrowthMb MB); average CPU $([math]::Round((($rows | Measure-Object CpuPercent -Average).Average), 1))% of one core; peak $((($rows | Measure-Object MemoryMb -Maximum).Maximum)) MB"
Write-Host $summary
$every = [math]::Max(1, [int](300 / $IntervalSeconds))
$table = ($rows | Where-Object { $rows.IndexOf($_) % $every -eq 0 } | Format-Table -AutoSize | Out-String)
Write-Host $table
if ($env:GITHUB_STEP_SUMMARY) { Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value "### Lathe soak`n$summary`n``````n$table``````" }
if ($env:SOAK_CSV) { $rows | Export-Csv -LiteralPath $env:SOAK_CSV -NoTypeInformation }
if ($growth -gt $GrowthMb) { throw "Memory grew by $growth MB over the soak (limit $GrowthMb MB)" }
