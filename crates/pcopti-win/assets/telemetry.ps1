param([int]$Parent)
$ErrorActionPreference = 'SilentlyContinue'
$maxMhz = (Get-CimInstance Win32_Processor | Select-Object -First 1).MaxClockSpeed
$totalMb = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1MB)
$smi = Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'
$hasSmi = Test-Path $smi
$counters = '\GPU Engine(*)\Utilization Percentage', '\Processor Information(_Total)\% Processor Utility', '\Processor Information(_Total)\% Processor Performance', '\Memory\Available MBytes'
$pause = Join-Path $PSScriptRoot 'telemetry.pause'
while (Get-Process -Id $Parent) {
  # The app creates this file while nobody is looking at the numbers (window hidden): read nothing until it is gone.
  if (Test-Path -LiteralPath $pause) { Start-Sleep -Milliseconds 500; continue }
  $samples = (Get-Counter -Counter $counters).CounterSamples
  $engines = @{}
  foreach ($x in $samples) {
    if ($x.Path -like '*\gpu engine(*' -and $x.InstanceName -match 'luid_(\w+)_phys_\d+_eng_\d+_engtype_(.*)$') {
      $k = $matches[1] + '|' + $matches[2]
      $engines[$k] = [double]$engines[$k] + $x.CookedValue
    }
  }
  $gpu = $null
  if ($engines.Count) { $gpu = [math]::Min(100, [math]::Round(($engines.Values | Measure-Object -Maximum).Maximum, 1)) }
  $cpu = ($samples | Where-Object Path -like '*% processor utility').CookedValue
  $perf = ($samples | Where-Object Path -like '*% processor performance').CookedValue
  $avail = ($samples | Where-Object Path -like '*available mbytes').CookedValue
  $o = [ordered]@{
    cpuLoad = $(if ($null -ne $cpu) { [math]::Min(100, [math]::Round($cpu, 1)) } else { $null })
    cpuClock = $(if ($perf -and $maxMhz) { [math]::Round($maxMhz * $perf / 100) } else { $null })
    gpuLoad = $gpu; gpuTemp = $null; gpuClock = $null; cpuTemp = $null
    ramUsedGb = $(if ($null -ne $avail) { [math]::Round(($totalMb - $avail) / 1024, 1) } else { $null })
  }
  if ($hasSmi) {
    $q = & $smi --query-gpu=temperature.gpu,clocks.gr,utilization.gpu --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($q) {
      $p = $q -split ',' | ForEach-Object { $_.Trim() }
      $o.gpuTemp = [double]$p[0]; $o.gpuClock = [double]$p[1]
      if ($null -eq $o.gpuLoad) { $o.gpuLoad = [double]$p[2] }
    }
  }
  [Console]::Out.WriteLine(($o | ConvertTo-Json -Compress))
  [Console]::Out.Flush()
}
