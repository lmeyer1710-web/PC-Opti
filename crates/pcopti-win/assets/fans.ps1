# PC-Opti fan control: sensors, fan test and automatic fan curves.
# One script, run by the app (Action = what to do) and by the Windows startup task (Action = Service).
# Progress and results are files in the data folder; the app reads them.
param(
    [Parameter(Mandatory)][ValidateSet('Status', 'Setup', 'Test', 'Stop', 'Apply', 'Remove', 'Service', 'LibCheck')][string]$Action,
    [string]$DataDir,
    [ValidateSet('Cpu', 'Gpu', 'Game')][string]$Load = 'Cpu',
    [double]$CpuTarget = 80,
    [double]$GpuTarget = 75,
    [string]$ExpectedSha256
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ($DataDir) { $env:PCOPTI_DATA = $DataDir }
$script:PCOptiEntryScript = $PSCommandPath

function Test-PCOptiWindows {
    return ($env:OS -eq 'Windows_NT')
}

function Test-PCOptiAdmin {
    if (-not (Test-PCOptiWindows)) { return $false }
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-PCOptiDataDir {
    if ($env:PCOPTI_DATA) { $dir = $env:PCOPTI_DATA }
    else { $dir = Join-Path $env:LOCALAPPDATA 'PCOpti' }
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    return $dir
}

function Get-PCOptiPath {
    param([Parameter(Mandatory)][string]$Name)
    return (Join-Path (Get-PCOptiDataDir) $Name)
}

function Read-PCOptiJson {
    param([Parameter(Mandatory)][string]$Path, $Default = $null)
    if (Test-Path $Path) {
        $raw = Get-Content -Path $Path -Raw
        if ($raw -and $raw.Trim()) { return ($raw | ConvertFrom-Json) }
    }
    return $Default
}

function Write-PCOptiJson {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyCollection()][AllowNull()]$InputObject)
    $dir = Split-Path -Path $Path -Parent
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    ConvertTo-Json -InputObject $InputObject -Depth 10 | Set-Content -Path $Path -Encoding UTF8
}

function Write-PCOptiLog {
    param([Parameter(Mandatory)][string]$Message, [string]$File = 'pcopti.log')
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Message
    try { Add-Content -Path (Get-PCOptiPath $File) -Value $line -Encoding UTF8 } catch { Write-Verbose "log write failed: $_" }
}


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
#   * When the test finishes, the new curves are applied automatically by PC-Opti's
#     background fan controller (see Start-PCOptiFanService below).

$script:Lhm = $null

# The sensor library and everything it needs, from nuget.org, pinned so the set always matches.
# Windows PowerShell 5.1 runs on .NET Framework 4.x, so each package contributes its net4x build.
$script:LhmVersion = '0.9.6'
# Each package is pinned by the SHA-256 of its .nupkg; a download that does not match is thrown away.
$script:LhmPackages = @(
    @('LibreHardwareMonitorLib', '0.9.6', '60db5e0d9135f4658b385cae139d3b9eaeac0a8e867d322d20b5dbe4c4039197'),
    @('DiskInfoToolkit', '1.1.2', 'a997f0b3701e20b2ab9296e07ee4f74f877e75015277fb6bd314ade1e2c4db13'),
    @('BlackSharp.Core', '1.0.7', '4f713fe18ee7c85a7c49f28309adaa815714333326aa81fd4d4a81619ecaa0ab'),
    @('HidSharp', '2.6.4', 'cf55d4b4d7b42dc1d8496b7b592ba00d1ecd48a70bc07bd8dabd3e9976d108e7'),
    @('RAMSPDToolkit-NDD', '1.4.2', '57c893824a68c71538055f242586616d4205a671c300897c21b2a6f88270ce64'),
    @('System.Management', '10.0.2', 'bb40e7e33254bd2a5fb66b6f476e1e9ea28f0f1c403172696afdbfb1f8b06221'),
    @('System.CodeDom', '10.0.2', '30028b346c7b99ccdc484ea7edbdc7bd038b3c2f007e4e4cbfa3d45768651c2d'),
    @('System.Memory', '4.6.3', '26078aeb758c9ae985e8bf851f973026061da6a5eb4837204d0c2d2204c72955'),
    @('System.Buffers', '4.6.1', 'b00451e91d016fbec091ad1e361f3a7015e1d91d4047f7e48a74455b2a673d79'),
    @('System.Numerics.Vectors', '4.6.1', '2bc500a86dcb02f2032d6d877f9e2d6e9e4a79080e57239b4198679d4031f2c7'),
    @('System.Runtime.CompilerServices.Unsafe', '6.1.2', '5f6a7f53af3465f92beb6da873ebe0e496206c313313b98badee4355a6b25937'),
    @('System.Threading.AccessControl', '10.0.3', '9f4f28238e13c6cc47b789a4a1d5647997747594dfcfd45c1526f9b671cde073'),
    @('System.Security.AccessControl', '6.0.0', 'a8ec961016cdaf7123c92f9eb451bcff331bb8f8c0f8ef9d8bbd7b24ff42c728'),
    @('System.Security.Principal.Windows', '5.0.0', '081390c25f6f78592b28ada853c24514488a221fe9f9a24efaaf5373643ff3d6')
)

function Get-PCOptiHardwareLibDir { Join-Path (Get-PCOptiPath 'tools') "lhm-nuget-$($script:LhmVersion)" }

function Find-PCOptiHardwareLib {
    $dll = Join-Path (Get-PCOptiHardwareLibDir) 'LibreHardwareMonitorLib.dll'
    if ($env:PCOPTI_LHM -and (Test-Path $env:PCOPTI_LHM)) { return $env:PCOPTI_LHM }
    if (Test-Path $dll) { return $dll }
    return $null
}

function Install-PCOptiHardwareLib {
    [CmdletBinding()]
    param([string]$Dest = (Get-PCOptiHardwareLibDir))
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $dest = $Dest
    $work = Join-Path $dest '_download'
    New-Item -ItemType Directory -Path $work -Force | Out-Null
    # Best build first; the first folder a package has wins.
    $folders = 'runtimes/win-x64/lib/net472/', 'lib/net472/', 'lib/net471/', 'lib/net47/', 'lib/net462/', 'lib/net461/', 'lib/net46/', 'lib/net45/', 'lib/netstandard2.0/'
    foreach ($pkg in $script:LhmPackages) {
        $id = $pkg[0]; $ver = $pkg[1]
        $file = Join-Path $work "$id.$ver.nupkg"
        $url = "https://api.nuget.org/v3-flatcontainer/$($id.ToLower())/$ver/$($id.ToLower()).$ver.nupkg"
        Invoke-WebRequest -Uri $url -OutFile $file -UseBasicParsing -Headers @{ 'User-Agent' = 'PCOpti' }
        if ((Get-PCOptiFileHash $file) -ne $pkg[2]) {
            Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
            throw "$id $ver does not match its pinned checksum, so it was not used."
        }
        $zip = [IO.Compression.ZipFile]::OpenRead($file)
        try {
            $names = @($zip.Entries | Where-Object { $_.FullName -like '*.dll' })
            $folder = $folders | Where-Object { $f = $_; $names | Where-Object { $_.FullName.StartsWith($f) } } | Select-Object -First 1
            if (-not $folder) { throw "$id $ver has no build for Windows PowerShell." }
            foreach ($e in ($names | Where-Object { $_.FullName.StartsWith($folder) })) {
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $dest $e.Name), $true)
            }
        }
        finally { $zip.Dispose() }
    }
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
    Get-ChildItem $dest -File | Unblock-File -ErrorAction SilentlyContinue
    $dll = Join-Path $dest 'LibreHardwareMonitorLib.dll'
    if (-not (Test-Path -LiteralPath $dll)) { throw 'The sensor library download had no LibreHardwareMonitorLib.dll.' }
    Write-PCOptiLog "installed LibreHardwareMonitorLib $($script:LhmVersion) with $($script:LhmPackages.Count) packages"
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
    # A valid signature from anyone is not enough: it must be the PawnIO author's certificate (read from release 2.2.0:
    # E=admin@namazso.eu, CN=namazso.eu, O=namazso, C=HU). The name is pinned, not the thumbprint, so a renewed certificate keeps working.
    $parts = @($sig.SignerCertificate.Subject -split ',\s*')
    foreach ($want in 'CN=namazso.eu', 'O=namazso', 'E=admin@namazso.eu') {
        if ($parts -notcontains $want) { Remove-Item $dest -Force; throw "The PawnIO installer is not signed by its author ($($sig.SignerCertificate.Subject)), so it wasn't run." }
    }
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

# Loads the library and returns a Computer object. Version mismatches between the library and the
# System.* packages are common on .NET Framework, so any assembly Windows can't bind exactly is
# loaded from the library folder by name. Errors say which file is the problem.
function New-PCOptiComputer {
    $dll = Find-PCOptiHardwareLib
    if (-not $dll) { throw "Couldn't find the sensor library. Run Set up fan control again." }
    $dir = Split-Path $dll
    if (-not ('PCOptiResolver' -as [type])) {
        Add-Type -TypeDefinition @'
using System; using System.IO; using System.Reflection;
public static class PCOptiResolver {
    public static string Dir;
    public static void Install(string dir) { Dir = dir; AppDomain.CurrentDomain.AssemblyResolve += Resolve; }
    static Assembly Resolve(object sender, ResolveEventArgs e) {
        string f = Path.Combine(Dir, new AssemblyName(e.Name).Name + ".dll");
        return File.Exists(f) ? Assembly.LoadFrom(f) : null;
    }
}
'@
        [PCOptiResolver]::Install($dir)
    }
    try {
        $asm = [Reflection.Assembly]::LoadFrom($dll)
        $type = $asm.GetType('LibreHardwareMonitor.Hardware.Computer', $true)
        return [Activator]::CreateInstance($type)
    }
    catch {
        $ex = $_.Exception
        while ($ex.InnerException) { $ex = $ex.InnerException }
        $detail = $ex.Message
        if ($ex -is [Reflection.ReflectionTypeLoadException]) { $detail = (@($ex.LoaderExceptions | ForEach-Object { $_.Message } | Select-Object -Unique) -join ' ') }
        throw "The sensor library could not start: $detail"
    }
}

function Open-PCOptiHardware {
    if ($script:Lhm) { return $script:Lhm }
    if (-not (Test-PCOptiAdmin)) { throw 'Reading fans needs admin rights.' }
    if (-not (Find-PCOptiHardwareLib) -or -not (Test-PCOptiPawnIO)) { $null = Install-PCOptiFanPrerequisite }
    $c = New-PCOptiComputer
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
    # Prefer the dedicated card: Ryzen CPUs also expose their small built-in GPU.
    $gpu = $sensors | Where-Object { $_.HwType -match '^Gpu' -and [string]$_.Sensor.SensorType -eq 'Temperature' -and $_.Sensor.Name -match 'Core|GPU$|Edge' } |
        Sort-Object { switch ($_.HwType) { 'GpuNvidia' { 0 } 'GpuAmd' { if ($_.Hardware -match 'RX|Pro') { 1 } else { 3 } } default { 2 } } } | Select-Object -First 1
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
    $Target = [math]::Round([math]::Max(0, [math]::Min($Target, $Limit - 6)))   # bound the curve below its safety point
    $mid = [math]::Round($Floor + ($LoadDuty - $Floor) / 2)
    $midTemp = $Target - 15
    $startTemp = [math]::Min(40, $midTemp - 1)
    @(
        [pscustomobject]@{ TempC = $startTemp; Duty = [math]::Round($Floor) }
        [pscustomobject]@{ TempC = $midTemp; Duty = $(if ($mid -lt $Floor) { [math]::Round($Floor) } else { $mid }) }
        [pscustomobject]@{ TempC = $Target; Duty = [math]::Round([math]::Max($Floor, $LoadDuty)) }
        [pscustomobject]@{ TempC = [math]::Round($Limit - 5); Duty = 100 }
    )
}

function Invoke-PCOptiFanOptimizer {
    [CmdletBinding()]
    param(
        [ValidateSet('Cpu', 'Gpu', 'Game')][string]$Load = 'Cpu',
        [double]$CpuTarget = 80, [double]$GpuTarget = 75,
        [double]$CpuLimit = 92, [double]$GpuLimit = 85,
        [int]$MaxSecondsPerStep = 90,
        [string[]]$ExcludeFans = @(),
        [switch]$NoAutoApply
    )
    # Ryzen 7000/9000 (non-X3D) run all-core loads at 95 C by design; a 92 C limit would always trip.
    try {
        $cpuName = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
        if ($cpuName -match 'Ryzen\s+\d+\s+[79]\d{3}' -and $cpuName -notmatch 'X3D') {
            if (-not $PSBoundParameters.ContainsKey('CpuLimit')) { $CpuLimit = 97 }
            if (-not $PSBoundParameters.ContainsKey('CpuTarget')) { $CpuTarget = 88 }
        }
    }
    catch { Write-Verbose 'cpu name unavailable' }
    $progressFile = Get-PCOptiPath 'fans-progress.txt'
    $abortFile = Get-PCOptiPath 'fans-abort'
    Remove-Item $abortFile -ErrorAction SilentlyContinue
    $say = { param($m) Set-Content -Path $progressFile -Value $m; Write-PCOptiLog $m -File 'fans.log' }
    $serviceWasRunning = $false; $applied = $false; $ctx = $null
    $pool = $null; $jobs = @()
    $stopLoad = {
        foreach ($j in $jobs) { try { $j.Ps.Stop(); $j.Ps.Dispose() } catch { Write-Verbose $_ } }
        if ($pool) { $pool.Close() }
    }
    $setAll = { param($pct) foreach ($c in $controls) { if (-not $c.Locked) { Set-PCOptiFanDuty -Control $c -Percent $pct } } }

    # Safety check used by every wait: above a limit, all fans to 100% and stop.
    $guard = {
        param($label)
        if (Test-Path $abortFile) { throw 'Stopped by you.' }
        $t = Read-PCOptiTemps -Ctx $ctx
        if (($t.Cpu -and $t.Cpu -ge $CpuLimit) -or ($t.Gpu -and $t.Gpu -ge $GpuLimit)) {
            foreach ($c in $ctx.Controls) { Set-PCOptiFanDuty -Control $c -Percent 100 }
            throw "Safety stop: CPU $($t.Cpu) C / GPU $($t.Gpu) C reached the limit during '$label'. All fans were set to 100%."
        }
        return $t
    }
    $wait = { param($sec) for ($w = 0; $w -lt $sec; $w += 2) { $null = & $guard 'fan mapping'; Start-Sleep -Seconds 2 } }

    # Waits for temperatures to level off; aborts everything above the safety limits.
    $settle = {
        param($label, $minSeconds)
        $hist = New-Object System.Collections.Generic.List[double]
        $start = Get-Date
        while ($true) {
            Start-Sleep -Seconds 2
            $t = & $guard $label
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
        $serviceWasRunning = Stop-PCOptiFanService -Disable   # the test needs the fans to itself
        $ctx = Get-PCOptiFanContext
        if (-not $ctx.Controls) { throw 'No controllable fans found. Restart the PC once (so the PawnIO driver loads) and try again. Some motherboards are not supported.' }
        if (-not $ctx.CpuTemp) { throw "Couldn't find a CPU temperature sensor." }
        $controls = @($ctx.Controls | Where-Object { $n = "$($_.Hardware) / $($_.Sensor.Name)"; -not ($ExcludeFans | Where-Object { $n -like "*$_*" }) })

        # ---- 1. Map each control to its fan and find the lowest safe speed (at idle) ----
        & $say 'Learning which control drives which fan...'
        foreach ($c in $controls) {
            $c | Add-Member -Force Label "$($c.Hardware) / $($c.Sensor.Name)"
            $c | Add-Member -Force Locked ($c.Sensor.Name -match 'Pump' -or $c.Hardware -match 'Pump')
            if ($c.Locked) { Set-PCOptiFanDuty -Control $c -Percent 100 }   # pumps always full speed
        }
        & $setAll 60; & $wait 8
        foreach ($c in $controls) {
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
            if ($bestIdx -lt 0) { $c.Locked = $true; & $say "$($c.Label): no fan responded, leaving it at full speed."; Set-PCOptiFanDuty -Control $c -Percent 100; continue }
            # Pumps barely slow down when their duty drops; never take them below 100%.
            if ($c.RpmAt100 -gt 2000 -and $c.RpmAt30 -gt (0.6 * $c.RpmAt100)) {
                $c.Locked = $true; & $say "$($c.Label) looks like a pump; leaving it at 100%."
                Set-PCOptiFanDuty -Control $c -Percent 100; continue
            }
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
        if ($Load -ne 'Game') {
            # Cpu: every core. Gpu: the app's 3D test window loads the graphics card; half the cores
            # run alongside it, like a game's CPU side.
            $threads = if ($Load -eq 'Gpu') { [math]::Max(1, [int]([Environment]::ProcessorCount / 2)) } else { [Environment]::ProcessorCount }
            & $say $(if ($Load -eq 'Gpu') { "3D stress test running with CPU load on $threads threads..." } else { 'Starting CPU load on all cores...' })
            $pool = [runspacefactory]::CreateRunspacePool(1, $threads); $pool.Open()
            for ($i = 0; $i -lt $threads; $i++) {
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
        if (-not $NoAutoApply) {
            Reset-PCOptiFans -Ctx $ctx; Close-PCOptiHardware
            try { Install-PCOptiFanService; $applied = $true } catch { Write-PCOptiLog "auto-apply failed: $($_.Exception.Message)" -File 'errors.log' }
        }
        $report | Add-Member -Force AutoApplied $applied
        & $say ("Done. Predicted under load: CPU {0} C{1}. {2}" -f $plan.PredictedCpu, $(if ($plan.PredictedGpu) { ", GPU $($plan.PredictedGpu) C" }), $(if ($applied) { 'Fan curves are now applied automatically.' } else { '' }))
        return $report
    }
    finally {
        & $stopLoad
        if ($script:Lhm -and $ctx) { Reset-PCOptiFans -Ctx $ctx }
        Close-PCOptiHardware
        Remove-Item $abortFile -ErrorAction SilentlyContinue
        # If the test failed or wasn't auto-applied, put the previous automatic fan control back.
        if ($serviceWasRunning -and -not $applied) {
            try { Enable-ScheduledTask -TaskName $script:FanTaskName | Out-Null; Start-ScheduledTask -TaskName $script:FanTaskName } catch { Write-Verbose 'restart failed' }
        }
        Write-PCOptiLog 'test finished; fans handed back' -File 'fans.log'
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
    $lines += 'PC-Opti applies these curves automatically in the background (and at every boot). Turn it off any time to hand the fans back to the BIOS.'
    return ($lines -join "`r`n")
}

# ---------- automatic fan control (applies the plan continuously) ----------
#
# Motherboards don't let Windows software write BIOS fan curves, so PC-Opti runs the
# curves itself as a background task that starts with Windows (as SYSTEM, hidden).
# Failsafes:
#   * temperature at or near the safety limit -> 100%
#   * sensors unreadable for 3 checks in a row -> fans handed back to BIOS control
#   * stopping, crashing or uninstalling -> fans handed back to BIOS control; the task
#     also restarts itself within a minute if it ever dies
#   * fans speed up immediately but slow down gradually (no pulsing)

$script:FanTaskName = 'PCOpti Fan Control'

# Pure function: duty for a temperature from curve points (linear between points).
function Get-PCOptiCurveDuty {
    param([Parameter(Mandatory)][object[]]$Curve, [Parameter(Mandatory)][double]$Temp)
    $pts = @($Curve | Sort-Object { [double]$_.TempC })
    if ($Temp -le [double]$pts[0].TempC) { return [double]$pts[0].Duty }
    for ($i = 1; $i -lt $pts.Count; $i++) {
        $a = $pts[$i - 1]; $b = $pts[$i]
        if ($Temp -le [double]$b.TempC) {
            $span = [double]$b.TempC - [double]$a.TempC
            if ($span -le 0) { return [double]$b.Duty }
            return [double]$a.Duty + ([double]$b.Duty - [double]$a.Duty) * ($Temp - [double]$a.TempC) / $span
        }
    }
    return [double]$pts[-1].Duty
}

# Pure function: speed up at once, slow down by at most $StepDown per check.
function Get-PCOptiSmoothedDuty {
    param([double]$Last, [Parameter(Mandatory)][double]$Target, [double]$StepDown = 3)
    if ($Last -le 0 -or $Target -ge $Last) { return $Target }
    return [math]::Max($Target, $Last - $StepDown)
}

function Start-PCOptiFanService {
    [CmdletBinding()]
    param([int]$IntervalSeconds = 2)
    $plan = Get-PCOptiFanPlanReport
    if (-not $plan) { throw 'No fan plan yet. Run the fan optimizer first.' }
    $statusFile = Get-PCOptiPath 'fan-service.json'
    $stopFile = Get-PCOptiPath 'fan-service-stop'
    Remove-Item $stopFile -ErrorAction SilentlyContinue
    $ctx = Get-PCOptiFanContext
    $fans = @(foreach ($f in @($plan.Fans)) {
            if (-not $f.Curve) { continue }   # pumps and unmeasured fans stay on BIOS control
            $ctl = $ctx.Controls | Where-Object { "$($_.Hardware) / $($_.Sensor.Name)" -eq $f.Fan } | Select-Object -First 1
            if ($ctl) { [pscustomobject]@{ Plan = $f; Control = $ctl; Last = 0.0 } }
        })
    if (-not $fans) { throw 'None of the planned fans were found. Run the fan optimizer again.' }
    $limits = $plan.Targets
    $fails = 0; $handedBack = $false
    Write-PCOptiLog "fan service started (pid $PID, $($fans.Count) fans)" -File 'fans.log'
    try {
        while (-not (Test-Path $stopFile)) {
            $t = $null
            try { $t = Read-PCOptiTemps -Ctx $ctx } catch { $t = $null }
            if (-not $t -or ($null -eq $t.Cpu -and $null -eq $t.Gpu)) {
                $fails++
                if ($fails -ge 3 -and -not $handedBack) { Reset-PCOptiFans -Ctx $ctx; $handedBack = $true; Write-PCOptiLog 'sensors unreadable: fans handed back to BIOS' -File 'fans.log' }
            }
            else {
                $fails = 0; $handedBack = $false
                foreach ($f in $fans) {
                    $useGpu = ($f.Plan.Follow -eq 'GPU' -and $null -ne $t.Gpu) -or ($null -eq $t.Cpu)
                    $temp = if ($useGpu) { [double]$t.Gpu } else { [double]$t.Cpu }
                    $limit = if ($useGpu) { [double]$limits.GpuLimit } else { [double]$limits.CpuLimit }
                    $target = Get-PCOptiCurveDuty -Curve @($f.Plan.Curve) -Temp $temp
                    if ($temp -ge ($limit - 3)) { $target = 100 }
                    $target = [math]::Max([double]$f.Plan.Floor, [math]::Min(100, $target))
                    $f.Last = Get-PCOptiSmoothedDuty -Last $f.Last -Target $target
                    Set-PCOptiFanDuty -Control $f.Control -Percent $f.Last
                }
                $st = [pscustomobject]@{
                    Pid = $PID; Updated = (Get-Date).ToString('s'); Cpu = $t.Cpu; Gpu = $t.Gpu
                    Fans = @($fans | ForEach-Object { [pscustomobject]@{ Fan = $_.Plan.Fan; Duty = [math]::Round($_.Last) } })
                }
                Write-PCOptiJson -Path $statusFile -InputObject $st
            }
            Start-Sleep -Seconds $IntervalSeconds
        }
    }
    finally {
        Reset-PCOptiFans -Ctx $ctx
        Close-PCOptiHardware
        Remove-Item $statusFile, $stopFile -ErrorAction SilentlyContinue
        Write-PCOptiLog 'fan service stopped; fans handed back to BIOS control' -File 'fans.log'
    }
}

function Get-PCOptiFanServiceStatus {
    $task = Get-ScheduledTask -TaskName $script:FanTaskName -ErrorAction SilentlyContinue
    $st = Read-PCOptiJson -Path (Get-PCOptiServicePath 'fan-service.json') -Default $null
    $running = $false
    if ($st -and $st.Updated) { $running = ((Get-Date) - [datetime]$st.Updated).TotalSeconds -lt 30 }
    [pscustomobject]@{
        Installed = [bool]$task; Running = $running
        Cpu = $(if ($running) { $st.Cpu } else { $null }); Gpu = $(if ($running) { $st.Gpu } else { $null })
        Fans = $(if ($running) { @($st.Fans) } else { @() })
    }
}

# The startup task runs as SYSTEM, so everything it runs or loads must be writable only by administrators.
# The user's data folder (ProgramData or LocalAppData) is not: whoever created it first may own it. So the task
# runs a copy of the script, the plan and the sensor library from a folder under Program Files, which Windows
# only lets administrators write to. Nothing the task runs comes from a user-writable place.
function Get-PCOptiServiceDir { Join-Path $env:ProgramFiles 'PC-Opti\fan-service' }
function Get-PCOptiServicePath { param([Parameter(Mandatory)][string]$Name) Join-Path (Get-PCOptiServiceDir) $Name }

# Makes the folder owned by Administrators, with SYSTEM and Administrators able to write and everyone else
# only read. Inherited rules are removed, so a folder that was pre-created with other rights is reset.
function Protect-PCOptiServiceDir {
    param([Parameter(Mandatory)][string]$Dir)
    if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
    $item = Get-Item -LiteralPath $Dir -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "$Dir is a link, so it was not used." }
    & icacls.exe $Dir /setowner '*S-1-5-32-544' /Q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not set the owner of $Dir." }
    & icacls.exe $Dir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' /Q | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not lock $Dir to administrators." }
    # Start empty: nothing that was in it before is trusted.
    Get-ChildItem -LiteralPath $Dir -Force | Remove-Item -Recurse -Force
}

# True when only SYSTEM, Administrators and TrustedInstaller can write to the folder (used to check the result).
function Test-PCOptiServiceDirLocked {
    param([Parameter(Mandatory)][string]$Dir)
    $trusted = 'NT AUTHORITY\SYSTEM', 'BUILTIN\Administrators', 'NT SERVICE\TrustedInstaller', 'CREATOR OWNER'
    $write = [Security.AccessControl.FileSystemRights]::WriteData -bor [Security.AccessControl.FileSystemRights]::AppendData -bor
        [Security.AccessControl.FileSystemRights]::Delete -bor [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [Security.AccessControl.FileSystemRights]::TakeOwnership -bor [Security.AccessControl.FileSystemRights]::CreateFiles -bor
        [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles
    $acl = Get-Acl -LiteralPath $Dir
    if ($acl.Owner -notin 'BUILTIN\Administrators', 'NT AUTHORITY\SYSTEM', 'NT SERVICE\TrustedInstaller') { return $false }
    foreach ($r in $acl.Access) {
        if ($r.AccessControlType -ne 'Allow') { continue }
        if (($r.FileSystemRights -band $write) -and ($r.IdentityReference.Value -notin $trusted)) { return $false }
    }
    return $true
}

function Get-PCOptiFileHash { param([Parameter(Mandatory)][string]$Path) (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

# Starts automatic fan control now and at every boot. -ExpectedSha256 is the hash of the script the app wrote;
# the copy the task will run must match it, or nothing is installed.
function Install-PCOptiFanService {
    param([string]$EntryScript = $script:PCOptiEntryScript, [string]$ExpectedSha256 = $script:ExpectedSha256)
    if (-not (Get-PCOptiFanPlanReport)) { throw 'Run the fan optimizer first.' }
    if (-not (Test-PCOptiAdmin)) { throw 'Automatic fan control needs admin rights to set up.' }
    $dir = Get-PCOptiServiceDir
    $null = Stop-PCOptiFanService -Disable
    Protect-PCOptiServiceDir -Dir $dir
    if (-not (Test-PCOptiServiceDirLocked -Dir $dir)) { throw "$dir could not be locked to administrators, so automatic fan control was not installed." }
    # Copy first (into the locked folder), then check the copy, so the file that is checked is the file that runs.
    $script = Join-Path $dir 'fans.ps1'
    Copy-Item -LiteralPath $EntryScript -Destination $script -Force
    if (-not $ExpectedSha256 -or (Get-PCOptiFileHash $script) -ne $ExpectedSha256.ToLowerInvariant()) {
        Remove-Item -LiteralPath $script -Force -ErrorAction SilentlyContinue
        throw 'The fan script does not match what the app wrote, so automatic fan control was not installed.'
    }
    Copy-Item -LiteralPath (Get-PCOptiPath 'fan-plan.json') -Destination (Join-Path $dir 'fan-plan.json') -Force
    # The sensor library is downloaded again straight into the locked folder and each package is checked against
    # its pinned checksum; nothing is copied from the user's data folder.
    $null = Install-PCOptiHardwareLib -Dest (Join-Path $dir ('tools\lhm-nuget-' + $script:LhmVersion))
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`" -Action Service -DataDir `"$dir`""
    $trigger = New-ScheduledTaskTrigger -AtStartup
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew -StartWhenAvailable
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    Register-ScheduledTask -TaskName $script:FanTaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
    Remove-Item (Get-PCOptiPath 'fan-auto-off') -ErrorAction SilentlyContinue
    Start-ScheduledTask -TaskName $script:FanTaskName
    Write-PCOptiLog 'automatic fan control installed' -File 'fans.log'
}

# Asks the service to hand fans back to the BIOS and exit. -Disable also keeps the task
# from restarting itself (used during the fan test). Returns $true if it was installed.
function Stop-PCOptiFanService {
    param([switch]$Disable)
    $task = Get-ScheduledTask -TaskName $script:FanTaskName -ErrorAction SilentlyContinue
    if (-not $task) { return $false }
    if ($Disable) { Disable-ScheduledTask -TaskName $script:FanTaskName -ErrorAction SilentlyContinue | Out-Null }
    if (Test-Path -LiteralPath (Get-PCOptiServiceDir)) { Set-Content -Path (Get-PCOptiServicePath 'fan-service-stop') -Value 'stop' }
    for ($i = 0; $i -lt 15 -and (Get-ScheduledTask -TaskName $script:FanTaskName -ErrorAction SilentlyContinue).State -eq 'Running'; $i++) { Start-Sleep -Seconds 1 }
    Stop-ScheduledTask -TaskName $script:FanTaskName -ErrorAction SilentlyContinue
    Remove-Item (Get-PCOptiServicePath 'fan-service-stop') -ErrorAction SilentlyContinue
    return $true
}

function Uninstall-PCOptiFanService {
    $null = Stop-PCOptiFanService -Disable
    Unregister-ScheduledTask -TaskName $script:FanTaskName -Confirm:$false -ErrorAction SilentlyContinue
    Set-Content -Path (Get-PCOptiPath 'fan-auto-off') -Value 'turned off by user'
    try { $ctx = Get-PCOptiFanContext; Reset-PCOptiFans -Ctx $ctx } catch { Write-Verbose 'reset skipped' } finally { Close-PCOptiHardware }
    Remove-Item -LiteralPath (Get-PCOptiServiceDir) -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $env:ProgramFiles 'PC-Opti\fan-run') -Recurse -Force -ErrorAction SilentlyContinue
    Write-PCOptiLog 'automatic fan control removed; fans on BIOS control' -File 'fans.log'
}


# ---------------------------------------------------------------- entry point

function Test-PCOptiTestRunning {
    $f = Get-PCOptiPath 'fans-test.pid'
    if (-not (Test-Path $f)) { return $false }
    $id = [int](Get-Content $f -Raw)
    $p = Get-Process -Id $id -ErrorAction SilentlyContinue
    if (-not $p) { Remove-Item $f -ErrorAction SilentlyContinue }
    return [bool]$p
}

function Get-PCOptiFanStatus {
    $setup = Get-PCOptiFanSetupStatus
    $svc = Get-PCOptiFanServiceStatus
    $progress = Get-PCOptiPath 'fans-progress.txt'
    $running = Test-PCOptiTestRunning
    [pscustomobject]@{
        Admin = (Test-PCOptiAdmin); Library = $setup.Library; PawnIO = $setup.PawnIO
        TestRunning = $running
        Progress = $(if (Test-Path $progress) { (Get-Content $progress -Raw).Trim() } else { '' })
        Error = $(if ((Test-Path (Get-PCOptiPath 'fans-error.txt'))) { (Get-Content (Get-PCOptiPath 'fans-error.txt') -Raw).Trim() } else { '' })
        Service = $svc
        Plan = (Get-PCOptiFanPlanReport)
    }
}

switch ($Action) {
    'Status' { Get-PCOptiFanStatus | ConvertTo-Json -Depth 10 -Compress }
    'Setup' { Install-PCOptiFanPrerequisite }
    'Test' {
        if (Test-PCOptiTestRunning) { throw 'A fan test is already running.' }
        Set-Content -Path (Get-PCOptiPath 'fans-test.pid') -Value $PID
        Remove-Item (Get-PCOptiPath 'fans-error.txt') -ErrorAction SilentlyContinue
        try { $null = Invoke-PCOptiFanOptimizer -Load $Load -CpuTarget $CpuTarget -GpuTarget $GpuTarget }
        catch { Set-Content -Path (Get-PCOptiPath 'fans-error.txt') -Value $_.Exception.Message; Write-PCOptiLog "test failed: $($_.Exception.Message)" -File 'fans.log' }
        finally { Remove-Item (Get-PCOptiPath 'fans-test.pid') -ErrorAction SilentlyContinue }
    }
    'Stop' { Stop-PCOptiFanOptimizer }
    'Apply' { Install-PCOptiFanService }
    'Remove' { Uninstall-PCOptiFanService }
    'Service' { Start-PCOptiFanService }
    'LibCheck' {
        $null = Install-PCOptiHardwareLib
        $c = New-PCOptiComputer
        $c.IsCpuEnabled = $true
        'OK: ' + $c.GetType().FullName + ' from ' + $c.GetType().Assembly.Location
    }
}
