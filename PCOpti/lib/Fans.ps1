# Fan optimizer: reads temperatures and fans through LibreHardwareMonitor
# (https://github.com/LibreHardwareMonitor/LibreHardwareMonitor), learns what each
# fan does under load, and works out the quietest fan speeds that keep your CPU
# and GPU at your target temperatures. Claude can review the results.
#
# Requirements, installed automatically on first use: LibreHardwareMonitorLib and the
# signed PawnIO driver (https://pawnio.eu) it uses for motherboard fans.
#
# Safety:
#   * Every test watches temperatures every 2 seconds. Above the safety limit all
#     fans go to 100% and the test stops.
#   * Fans are always handed back to the BIOS/automatic control when a test ends,
#     fails or is aborted.
#   * Pump headers and fans that don't respond are never slowed down.
#   * PC-Opti does not leave fans under its control: it gives you curves to enter in
#     your BIOS or in the Fan Control app.

$script:Lhm = $null

function Find-PCOptiHardwareLib {
    $candidates = @()
    if ($env:PCOPTI_LHM) { $candidates += $env:PCOPTI_LHM }
    $tools = Get-PCOptiPath 'tools'
    if (Test-Path $tools) {
        $all = @(Get-ChildItem $tools -Recurse -Filter 'LibreHardwareMonitorLib.dll' -ErrorAction SilentlyContinue)
        # Windows PowerShell 5.1 runs on .NET Framework, so prefer the net472 build there.
        $preferred = if ($PSVersionTable.PSEdition -eq 'Desktop') { 'net4' } else { 'net[5-9]' }
        $candidates += @($all | Sort-Object { if ($_.FullName -match $preferred) { 0 } else { 1 } } | ForEach-Object FullName)
    }
    return ($candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1)
}

function Install-PCOptiHardwareLib {
    [CmdletBinding()]
    param()
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/LibreHardwareMonitor/LibreHardwareMonitor/releases/latest' -Headers @{ 'User-Agent' = 'PCOpti' }
    $zips = @($rel.assets | Where-Object { $_.name -match '\.zip$' })
    $asset = $zips | Where-Object { $_.name -match 'net4' } | Select-Object -First 1
    if (-not $asset) { $asset = $zips | Where-Object { $_.name -notmatch 'net[5-9]|linux|arm' } | Select-Object -First 1 }
    if (-not $asset) { $asset = $zips | Select-Object -First 1 }
    if (-not $asset) { throw "No download found in LibreHardwareMonitor $($rel.tag_name)." }
    $dest = Join-Path (Get-PCOptiPath 'tools') ("lhm-" + $rel.tag_name)
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    $zip = Join-Path $dest $asset.name
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing -Headers @{ 'User-Agent' = 'PCOpti' }
    Expand-Archive -Path $zip -DestinationPath $dest -Force
    Remove-Item $zip -Force
    Get-ChildItem $dest -Recurse -File | Unblock-File -ErrorAction SilentlyContinue
    $dll = Find-PCOptiHardwareLib
    if (-not $dll) { throw "Downloaded $($asset.name) but it had no LibreHardwareMonitorLib.dll." }
    Write-PCOptiLog "installed LibreHardwareMonitor $($rel.tag_name)"
    return $dll
}

# PawnIO: the signed driver LibreHardwareMonitor uses for motherboard fans and sensors.
function Test-PCOptiPawnIO {
    if (Get-Service -Name 'PawnIO' -ErrorAction SilentlyContinue) { return $true }
    foreach ($root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
        $hit = Get-ChildItem $root -ErrorAction SilentlyContinue | Get-ItemProperty -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match 'PawnIO' }
        if ($hit) { return $true }
    }
    return $false
}

# Installs PawnIO silently: through winget when available (it checks the
# installer's hash), otherwise from the official GitHub release after checking
# its digital signature.
function Install-PCOptiPawnIO {
    [CmdletBinding()]
    param()
    if (Test-PCOptiPawnIO) { return 'PawnIO is already installed.' }
    if (-not (Test-PCOptiAdmin)) { throw 'Installing the PawnIO driver needs admin rights.' }
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        $out = & $winget.Source install --id namazso.PawnIO --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 | Out-String
        if (Test-PCOptiPawnIO) { Write-PCOptiLog 'PawnIO installed with winget'; return 'PawnIO installed (winget).' }
        Write-PCOptiLog "winget PawnIO install did not finish: $out" -File 'errors.log'
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/namazso/PawnIO.Setup/releases/latest' -Headers @{ 'User-Agent' = 'PCOpti' }
    $asset = $rel.assets | Where-Object { $_.name -match '^PawnIO_setup\.exe$' } | Select-Object -First 1
    if (-not $asset) { throw "Couldn't find PawnIO_setup.exe in PawnIO release $($rel.tag_name)." }
    $dest = Join-Path ([IO.Path]::GetTempPath()) 'PawnIO_setup.exe'
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $dest -UseBasicParsing -Headers @{ 'User-Agent' = 'PCOpti' }
    $sig = Get-AuthenticodeSignature -FilePath $dest
    if ($sig.Status -ne 'Valid') { Remove-Item $dest -Force; throw "The PawnIO installer's signature isn't valid ($($sig.Status)), so it wasn't run." }
    $p = Start-Process -FilePath $dest -ArgumentList '-install', '-silent' -Wait -PassThru
    Remove-Item $dest -Force -ErrorAction SilentlyContinue
    if (-not (Test-PCOptiPawnIO)) { throw "The PawnIO installer finished with code $($p.ExitCode) but the driver isn't installed." }
    Write-PCOptiLog "PawnIO $($rel.tag_name) installed"
    return "PawnIO $($rel.tag_name) installed."
}

function Get-PCOptiFanSetupStatus {
    [pscustomobject]@{ Library = [bool](Find-PCOptiHardwareLib); PawnIO = (Test-PCOptiPawnIO) }
}

# One step: sensor library + PawnIO driver, each only if missing.
function Install-PCOptiFanPrerequisite {
    [CmdletBinding()]
    param()
    $msgs = @()
    if (-not (Find-PCOptiHardwareLib)) { $null = Install-PCOptiHardwareLib; $msgs += 'Sensor library installed.' }
    if (-not (Test-PCOptiPawnIO)) { $msgs += (Install-PCOptiPawnIO) }
    if (-not $msgs) { $msgs += 'Fan control is already set up.' }
    return ($msgs -join ' ')
}

function Open-PCOptiHardware {
    if ($script:Lhm) { return $script:Lhm }
    if (-not (Test-PCOptiAdmin)) { throw 'Reading fans needs admin rights.' }
    if (-not (Find-PCOptiHardwareLib) -or -not (Test-PCOptiPawnIO)) { $null = Install-PCOptiFanPrerequisite }
    $dll = Find-PCOptiHardwareLib
    if (-not $dll) { throw "Couldn't set up the sensor library." }
    $dir = Split-Path $dll
    foreach ($dep in (Get-ChildItem $dir -Filter *.dll | Where-Object { $_.Name -ne 'LibreHardwareMonitorLib.dll' })) {
        try { $null = [Reflection.Assembly]::LoadFrom($dep.FullName) } catch { Write-Verbose "skip $($dep.Name)" }
    }
    $null = [Reflection.Assembly]::LoadFrom($dll)
    $c = New-Object LibreHardwareMonitor.Hardware.Computer
    $c.IsCpuEnabled = $true; $c.IsGpuEnabled = $true; $c.IsMotherboardEnabled = $true; $c.IsControllerEnabled = $true
    $c.Open()
    $script:Lhm = $c
    return $c
}

function Close-PCOptiHardware {
    if ($script:Lhm) { try { $script:Lhm.Close() } catch { Write-Verbose $_ }; $script:Lhm = $null }
}

function Get-PCOptiAllSensor {
    param([Parameter(Mandatory)]$Computer)
    foreach ($hw in $Computer.Hardware) {
        $hw.Update()
        foreach ($s in $hw.Sensors) { [pscustomobject]@{ Hardware = $hw.Name; HwType = [string]$hw.HardwareType; Sensor = $s } }
        foreach ($sub in $hw.SubHardware) {
            $sub.Update()
            foreach ($s in $sub.Sensors) { [pscustomobject]@{ Hardware = $sub.Name; HwType = [string]$hw.HardwareType; Sensor = $s } }
        }
    }
}

# Snapshot of temperatures, fan speeds and fan controls.
function Get-PCOptiSensorReading {
    [CmdletBinding()]
    param()
    $c = Open-PCOptiHardware
    foreach ($x in (Get-PCOptiAllSensor -Computer $c)) {
        $t = [string]$x.Sensor.SensorType
        if ($t -notin 'Temperature', 'Fan', 'Control') { continue }
        [pscustomobject]@{
            Type = $t; Hardware = $x.Hardware; Name = $x.Sensor.Name
            Value = $(if ($null -ne $x.Sensor.Value) { [math]::Round([double]$x.Sensor.Value, 1) } else { $null })
            Unit = switch ($t) { 'Temperature' { 'C' } 'Fan' { 'RPM' } 'Control' { '%' } }
            Id = [string]$x.Sensor.Identifier
        }
    }
}

function Get-PCOptiFanContext {
    $c = Open-PCOptiHardware
    $sensors = @(Get-PCOptiAllSensor -Computer $c)
    $controls = @($sensors | Where-Object { [string]$_.Sensor.SensorType -eq 'Control' -and $_.Sensor.Control })
    $fans = @($sensors | Where-Object { [string]$_.Sensor.SensorType -eq 'Fan' })
    $cpuT = @($sensors | Where-Object { $_.HwType -eq 'Cpu' -and [string]$_.Sensor.SensorType -eq 'Temperature' })
    $cpu = $cpuT | Where-Object { $_.Sensor.Name -match 'Package|Tctl|Tdie' } | Select-Object -First 1
    if (-not $cpu) { $cpu = $cpuT | Where-Object { $_.Sensor.Name -match 'Max|Average|Core' } | Select-Object -First 1 }
    $gpu = $sensors | Where-Object { $_.HwType -match '^Gpu' -and [string]$_.Sensor.SensorType -eq 'Temperature' -and $_.Sensor.Name -match 'Core|GPU$|Edge' } | Select-Object -First 1
    [pscustomobject]@{ Computer = $c; Controls = $controls; Fans = $fans; CpuTemp = $cpu; GpuTemp = $gpu }
}

function Read-PCOptiTemps {
    param([Parameter(Mandatory)]$Ctx)
    foreach ($hw in $Ctx.Computer.Hardware) { $hw.Update(); foreach ($sub in $hw.SubHardware) { $sub.Update() } }
    [pscustomobject]@{
        Cpu = $(if ($Ctx.CpuTemp -and $null -ne $Ctx.CpuTemp.Sensor.Value) { [double]$Ctx.CpuTemp.Sensor.Value } else { $null })
        Gpu = $(if ($Ctx.GpuTemp -and $null -ne $Ctx.GpuTemp.Sensor.Value) { [double]$Ctx.GpuTemp.Sensor.Value } else { $null })
        Rpm = @($Ctx.Fans | ForEach-Object { if ($null -ne $_.Sensor.Value) { [double]$_.Sensor.Value } else { 0.0 } })
    }
}

function Set-PCOptiFanDuty {
    param([Parameter(Mandatory)]$Control, [Parameter(Mandatory)][double]$Percent)
    $Control.Sensor.Control.SetSoftware([single][math]::Max(0, [math]::Min(100, $Percent)))
}

function Reset-PCOptiFans {
    param($Ctx)
    foreach ($ctl in @($Ctx.Controls)) { try { $ctl.Sensor.Control.SetDefault() } catch { Write-Verbose "reset failed: $($ctl.Sensor.Name)" } }
}

# Predicted load temperatures for a set of duties, from temps measured with all fans at 50%.
function Get-PCOptiFanPrediction {
    param([object[]]$Fans, [hashtable]$Duty, [double]$CpuAt50, [double]$GpuAt50)
    $cpu = $CpuAt50
    $gpu = $GpuAt50
    foreach ($f in $Fans) {
        $delta = [double]$Duty[$f.Name] - 50
        $cpu = $cpu - ([double]$f.CpuGain * $delta)
        if (-not [double]::IsNaN($gpu)) { $gpu = $gpu - ([double]$f.GpuGain * $delta) }
    }
    return [pscustomobject]@{ Cpu = $cpu; Gpu = $gpu }
}

# Pure function: given per-fan floors, temperature gains (degrees C per % duty) and
# noise weights, pick the quietest duties that bring each temperature to its target.
function Get-PCOptiFanPlan {
    param(
        [Parameter(Mandatory)][object[]]$Fans,          # objects: Name, Floor, CpuGain, GpuGain, NoiseWeight, Locked (bool)
        [Parameter(Mandatory)][double]$CpuAt50,
        [double]$GpuAt50 = [double]::NaN,
        [Parameter(Mandatory)][double]$CpuTarget,
        [double]$GpuTarget = 75,
        [int]$Step = 5
    )
    $duty = @{}
    foreach ($f in $Fans) {
        if ($f.Locked) { $duty[$f.Name] = 100.0 } else { $duty[$f.Name] = [double]$f.Floor }
    }
    for ($guard = 0; $guard -lt 500; $guard++) {
        $pred = Get-PCOptiFanPrediction -Fans $Fans -Duty $duty -CpuAt50 $CpuAt50 -GpuAt50 $GpuAt50
        $cpuOver = $pred.Cpu - $CpuTarget
        $gpuOver = -1.0
        if (-not [double]::IsNaN($pred.Gpu)) { $gpuOver = $pred.Gpu - $GpuTarget }
        if ($cpuOver -le 0 -and $gpuOver -le 0) { break }
        $best = $null
        $bestScore = 0.0
        foreach ($f in $Fans) {
            if ($f.Locked -or $duty[$f.Name] -ge 100) { continue }
            $benefit = 0.0
            if ($cpuOver -gt 0) { $benefit += [math]::Max(0.0, [double]$f.CpuGain) }
            if ($gpuOver -gt 0) { $benefit += [math]::Max(0.0, [double]$f.GpuGain) }
            $score = $benefit / [math]::Max(0.05, [double]$f.NoiseWeight)
            if ($score -gt $bestScore) { $bestScore = $score; $best = $f }
        }
        if ($null -eq $best) { break }   # no fan can help further
        $duty[$best.Name] = [math]::Min(100.0, $duty[$best.Name] + $Step)
    }
    $final = Get-PCOptiFanPrediction -Fans $Fans -Duty $duty -CpuAt50 $CpuAt50 -GpuAt50 $GpuAt50
    $predGpu = $null
    if (-not [double]::IsNaN($final.Gpu)) { $predGpu = [math]::Round($final.Gpu, 1) }
    return [pscustomobject]@{ Duty = $duty; PredictedCpu = [math]::Round($final.Cpu, 1); PredictedGpu = $predGpu }
}

# Fan curve points (temperature C -> duty %) from the planned load duty.
function New-PCOptiFanCurve {
    param([double]$Floor, [double]$LoadDuty, [double]$Target, [double]$Limit)
    $mid = [math]::Round($Floor + ($LoadDuty - $Floor) / 2)
    @(
        [pscustomobject]@{ TempC = 40; Duty = [math]::Round($Floor) }
        [pscustomobject]@{ TempC = [math]::Round($Target - 15); Duty = $(if ($mid -lt $Floor) { [math]::Round($Floor) } else { $mid }) }
        [pscustomobject]@{ TempC = [math]::Round($Target); Duty = [math]::Round([math]::Max($Floor, $LoadDuty)) }
        [pscustomobject]@{ TempC = [math]::Round($Limit - 5); Duty = 100 }
    )
}

function Invoke-PCOptiFanOptimizer {
    [CmdletBinding()]
    param(
        [ValidateSet('Cpu', 'Game')][string]$Load = 'Cpu',
        [double]$CpuTarget = 80, [double]$GpuTarget = 75,
        [double]$CpuLimit = 92, [double]$GpuLimit = 85,
        [int]$MaxSecondsPerStep = 90,
        [string[]]$ExcludeFans = @()
    )
    $progressFile = Get-PCOptiPath 'fans-progress.txt'
    $abortFile = Get-PCOptiPath 'fans-abort'
    Remove-Item $abortFile -ErrorAction SilentlyContinue
    $say = { param($m) Set-Content -Path $progressFile -Value $m; Write-PCOptiLog $m -File 'fans.log' }

    $ctx = Get-PCOptiFanContext
    if (-not $ctx.Controls) { throw 'No controllable fans found. Restart the PC once (so the PawnIO driver loads) and try again. Some motherboards are not supported.' }
    if (-not $ctx.CpuTemp) { throw "Couldn't find a CPU temperature sensor." }
    $controls = @($ctx.Controls | Where-Object { $n = "$($_.Hardware) / $($_.Sensor.Name)"; -not ($ExcludeFans | Where-Object { $n -like "*$_*" }) })

    $pool = $null; $jobs = @()
    $stopLoad = {
        foreach ($j in $jobs) { try { $j.Ps.Stop(); $j.Ps.Dispose() } catch { Write-Verbose $_ } }
        if ($pool) { $pool.Close() }
    }
    $setAll = { param($pct) foreach ($c in $controls) { if (-not $c.Locked) { Set-PCOptiFanDuty -Control $c -Percent $pct } } }

    $wait = { param($sec) for ($w = 0; $w -lt $sec; $w++) { if (Test-Path $abortFile) { throw 'Stopped by you.' }; Start-Sleep -Seconds 1 } }

    # Waits for temperatures to level off; aborts everything above the safety limits.
    $settle = {
        param($label, $minSeconds)
        $hist = New-Object System.Collections.Generic.List[double]
        $start = Get-Date
        while ($true) {
            Start-Sleep -Seconds 2
            if (Test-Path $abortFile) { throw 'Stopped by you.' }
            $t = Read-PCOptiTemps -Ctx $ctx
            if (($t.Cpu -and $t.Cpu -ge $CpuLimit) -or ($t.Gpu -and $t.Gpu -ge $GpuLimit)) {
                foreach ($c in $ctx.Controls) { Set-PCOptiFanDuty -Control $c -Percent 100 }
                throw "Safety stop: CPU $($t.Cpu) C / GPU $($t.Gpu) C reached the limit during '$label'. All fans were set to 100%."
            }
            $hist.Add($(if ($t.Cpu) { $t.Cpu } else { 0 }))
            $elapsed = ((Get-Date) - $start).TotalSeconds
            & $say ("{0}: CPU {1} C, GPU {2} C ({3:N0}s)" -f $label, $t.Cpu, $t.Gpu, $elapsed)
            if ($elapsed -ge $minSeconds -and $hist.Count -ge 10) {
                $recent = $hist.GetRange($hist.Count - 10, 10)
                if ((($recent | Measure-Object -Maximum).Maximum - ($recent | Measure-Object -Minimum).Minimum) -le 1.0) { return $t }
            }
            if ($elapsed -ge $MaxSecondsPerStep) { return $t }
        }
    }

    try {
        # ---- 1. Map each control to its fan and find the lowest safe speed (at idle) ----
        & $say 'Learning which control drives which fan...'
        & $setAll 60; & $wait 8
        foreach ($c in $controls) {
            $c | Add-Member -Force Label "$($c.Hardware) / $($c.Sensor.Name)"
            $c | Add-Member -Force Locked ($c.Sensor.Name -match 'Pump' -or $c.Hardware -match 'Pump')
            if ($c.Locked) { continue }
            Set-PCOptiFanDuty -Control $c -Percent 100; & $wait 7
            $hi = (Read-PCOptiTemps -Ctx $ctx).Rpm
            Set-PCOptiFanDuty -Control $c -Percent 30; & $wait 9
            $lo = (Read-PCOptiTemps -Ctx $ctx).Rpm
            $bestIdx = -1; $bestDelta = 150
            for ($i = 0; $i -lt $hi.Count; $i++) { $d = $hi[$i] - $lo[$i]; if ($d -gt $bestDelta) { $bestDelta = $d; $bestIdx = $i } }
            $c | Add-Member -Force FanIndex $bestIdx
            $c | Add-Member -Force RpmAt100 $(if ($bestIdx -ge 0) { $hi[$bestIdx] } else { 0 })
            $c | Add-Member -Force RpmAt30 $(if ($bestIdx -ge 0) { $lo[$bestIdx] } else { 0 })
            if ($bestIdx -lt 0) { $c.Locked = $true; & $say "$($c.Label): no fan responded, leaving it alone."; Set-PCOptiFanDuty -Control $c -Percent 60; continue }
            if ($c.RpmAt100 -gt 3200 -and $c.RpmAt30 -gt 2000) { $c.Locked = $true; & $say "$($c.Label) looks like a pump; leaving it at 100%." }
            # lowest duty that keeps the fan spinning reliably
            $floor = 30
            foreach ($try in 25, 20) {
                Set-PCOptiFanDuty -Control $c -Percent $try; & $wait 6
                if ((Read-PCOptiTemps -Ctx $ctx).Rpm[$bestIdx] -gt 300) { $floor = $try } else { break }
            }
            $c | Add-Member -Force Floor ([math]::Max(25, $floor + 5))
            Set-PCOptiFanDuty -Control $c -Percent 60
        }
        $active = @($controls | Where-Object { -not $_.Locked })
        if (-not $active) { throw 'None of the fans could be measured safely.' }
        foreach ($c in @($controls | Where-Object Locked)) { Set-PCOptiFanDuty -Control $c -Percent 100 }

        # ---- 2. Start the load ----
        if ($Load -eq 'Cpu') {
            & $say 'Starting CPU load on all cores...'
            $pool = [runspacefactory]::CreateRunspacePool(1, [Environment]::ProcessorCount); $pool.Open()
            for ($i = 0; $i -lt [Environment]::ProcessorCount; $i++) {
                $ps = [powershell]::Create().AddScript({ $x = 0.0; while ($true) { for ($k = 0; $k -lt 500000; $k++) { $x = [math]::Sqrt($x + $k) } } })
                $ps.RunspacePool = $pool
                $jobs += [pscustomobject]@{ Ps = $ps; Handle = $ps.BeginInvoke() }
            }
        }
        else { & $say 'Game mode: keep your game running in the same scene until the test finishes.' }

        # ---- 3. Experiments ----
        $results = [ordered]@{}
        & $setAll 100; $results['all100'] = & $settle 'All fans 100%' 45
        & $setAll 50;  $results['all50'] = & $settle 'All fans 50%' 45
        foreach ($c in $active) {
            & $setAll 50
            Set-PCOptiFanDuty -Control $c -Percent 100; $hiT = & $settle "$($c.Label) at 100%" 40
            Set-PCOptiFanDuty -Control $c -Percent $c.Floor; $loT = & $settle "$($c.Label) at $($c.Floor)%" 40
            $span = 100 - $c.Floor
            $c | Add-Member -Force CpuGain $(if ($hiT.Cpu -and $loT.Cpu) { [math]::Max(0, ($loT.Cpu - $hiT.Cpu) / $span) } else { 0 })
            $c | Add-Member -Force GpuGain $(if ($hiT.Gpu -and $loT.Gpu) { [math]::Max(0, ($loT.Gpu - $hiT.Gpu) / $span) } else { 0 })
            $c | Add-Member -Force NoiseWeight ([math]::Max(0.1, ($c.RpmAt100 - $c.RpmAt30) / 1000))
        }
        & $stopLoad; $jobs = @(); $pool = $null

        # ---- 4. Plan ----
        $fanModel = @($active | ForEach-Object { [pscustomobject]@{ Name = $_.Label; Floor = $_.Floor; CpuGain = $_.CpuGain; GpuGain = $_.GpuGain; NoiseWeight = $_.NoiseWeight; Locked = $false } })
        $gpu50 = if ($null -ne $results['all50'].Gpu) { [double]$results['all50'].Gpu } else { [double]::NaN }
        $plan = Get-PCOptiFanPlan -Fans $fanModel -CpuAt50 $results['all50'].Cpu -GpuAt50 $gpu50 -CpuTarget $CpuTarget -GpuTarget $GpuTarget
        $fansOut = foreach ($c in $controls) {
            if ($c.Locked) { [pscustomobject]@{ Fan = $c.Label; Role = 'Left alone (pump or not measurable)'; Floor = $null; LoadDuty = 100; CpuEffect = ''; GpuEffect = ''; Follow = ''; Curve = @() }; continue }
            $follow = if ($c.GpuGain -gt $c.CpuGain * 1.2) { 'GPU' } else { 'CPU' }
            $target = if ($follow -eq 'GPU') { $GpuTarget } else { $CpuTarget }
            $limit = if ($follow -eq 'GPU') { $GpuLimit } else { $CpuLimit }
            $d = $plan.Duty[$c.Label]
            [pscustomobject]@{
                Fan = $c.Label
                Role = $(if (($c.CpuGain + $c.GpuGain) -lt 0.02) { 'Barely affects temperatures: keep it quiet' } else { "Mostly cools the $follow" })
                Floor = $c.Floor; LoadDuty = $d
                CpuEffect = '{0:N1} C' -f ($c.CpuGain * (100 - $c.Floor)); GpuEffect = '{0:N1} C' -f ($c.GpuGain * (100 - $c.Floor))
                Follow = $follow
                Curve = @(New-PCOptiFanCurve -Floor $c.Floor -LoadDuty $d -Target $target -Limit $limit)
            }
        }
        $report = [pscustomobject]@{
            When = (Get-Date).ToString('s'); Load = $Load
            Targets = [pscustomobject]@{ Cpu = $CpuTarget; Gpu = $GpuTarget; CpuLimit = $CpuLimit; GpuLimit = $GpuLimit }
            AllFans100 = $results['all100']; AllFans50 = $results['all50']
            PredictedCpu = $plan.PredictedCpu; PredictedGpu = $plan.PredictedGpu
            Fans = @($fansOut)
        }
        Write-PCOptiJson -Path (Get-PCOptiPath 'fan-plan.json') -InputObject $report
        & $say ("Done. Predicted under load: CPU {0} C{1}." -f $plan.PredictedCpu, $(if ($plan.PredictedGpu) { ", GPU $($plan.PredictedGpu) C" }))
        return $report
    }
    finally {
        & $stopLoad
        Reset-PCOptiFans -Ctx $ctx
        Remove-Item $abortFile -ErrorAction SilentlyContinue
        Write-PCOptiLog 'fans handed back to automatic control' -File 'fans.log'
    }
}

function Stop-PCOptiFanOptimizer { Set-Content -Path (Get-PCOptiPath 'fans-abort') -Value 'stop' }

function Get-PCOptiFanPlanReport { Read-PCOptiJson -Path (Get-PCOptiPath 'fan-plan.json') -Default $null }

# Text you can follow in the BIOS or the Fan Control app.
function Format-PCOptiFanPlan {
    param([Parameter(Mandatory)]$Report)
    $lines = @("PC-Opti fan plan ($($Report.When), $($Report.Load) load)", "Targets: CPU $($Report.Targets.Cpu) C, GPU $($Report.Targets.Gpu) C", '')
    foreach ($f in $Report.Fans) {
        $lines += "$($f.Fan): $($f.Role)"
        if ($f.Curve) {
            $lines += "  Follow the $($f.Follow) temperature. Curve: " + ((@($f.Curve) | ForEach-Object { "$($_.TempC) C -> $($_.Duty)%" }) -join ', ')
        }
        $lines += ''
    }
    $lines += 'Enter these points in your BIOS fan settings (Q-Fan, Smart Fan, etc.) or in the Fan Control app.'
    return ($lines -join "`r`n")
}

# Asks Claude to sanity-check the measured data and the proposed curves.
function Invoke-PCOptiClaudeFanReview {
    [CmdletBinding()]
    param()
    $report = Get-PCOptiFanPlanReport
    if (-not $report) { throw 'Run the fan optimizer first.' }
    $system = 'You review fan-tuning results from PC-Opti, a Windows gaming optimizer. You get measured temperatures at different fan settings, each fan''s measured effect on CPU/GPU temperature, and proposed fan curves. In plain language: say which fans matter, whether the case airflow looks unbalanced (for example one fan doing all the work, or fans that barely help), whether the curves look safe and sensible, and concrete improvements (curve tweaks, fan placement, intake/exhaust direction, dust). Keep it under 250 words. Never suggest curves that let the CPU exceed 90 C or the GPU 83 C.'
    $text = "Fan optimizer results (JSON):`n" + (ConvertTo-Json -InputObject $report -Depth 8)
    return (Invoke-PCOptiClaudeText -System $system -Text $text)
}
