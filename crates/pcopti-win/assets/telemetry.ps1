param([int]$Parent)
$ErrorActionPreference = 'SilentlyContinue'
$maxMhz = (Get-CimInstance Win32_Processor | Select-Object -First 1).MaxClockSpeed
$totalMb = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1MB)
$smi = Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'
$hasSmi = Test-Path $smi
# The graphics card's "clock event reasons" as one number (NVML bit mask). Newer drivers call the field
# clocks_event_reasons, older ones clocks_throttle_reasons; the first name that answers is kept, and if neither does
# the question is never asked again (an older driver or a card that does not report it).
$reasonFields = @('clocks_event_reasons.active', 'clocks_throttle_reasons.active')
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
    gpuLoad = $gpu; gpuTemp = $null; gpuClock = $null; cpuTemp = $null; gpuThrottle = $null; gpuPowerW = $null
    ramUsedGb = $(if ($null -ne $avail) { [math]::Round(($totalMb - $avail) / 1024, 1) } else { $null })
  }
  if ($hasSmi) {
    $q = & $smi --query-gpu=temperature.gpu,clocks.gr,utilization.gpu,power.draw --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($q) {
      $p = $q -split ',' | ForEach-Object { $_.Trim() }
      $o.gpuTemp = [double]$p[0]; $o.gpuClock = [double]$p[1]
      if ($null -eq $o.gpuLoad) { $o.gpuLoad = [double]$p[2] }
      # A card that does not report power prints [N/A] or nothing: that stays null, never 0.
      $w = 0.0
      if ($p.Count -gt 3 -and [double]::TryParse($p[3], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$w) -and $w -ge 0) { $o.gpuPowerW = [math]::Round($w, 1) }
    }
    foreach ($field in $reasonFields) {
      $r = & $smi "--query-gpu=$field" --format=csv,noheader,nounits 2>$null | Select-Object -First 1
      # An exact hex number such as 0x0000000000000088, nothing else: "N/A" or an error text stays null.
      if ($LASTEXITCODE -eq 0 -and ([string]$r).Trim() -match '^0[xX]([0-9a-fA-F]{1,16})$') {
        $o.gpuThrottle = [double][Convert]::ToUInt64($matches[1], 16)
        $reasonFields = @($field)
        break
      }
    }
    if ($null -eq $o.gpuThrottle -and $reasonFields.Count -eq 2) { $reasonFields = @() }
  }
  [Console]::Out.WriteLine(($o | ConvertTo-Json -Compress))
  [Console]::Out.Flush()
}
