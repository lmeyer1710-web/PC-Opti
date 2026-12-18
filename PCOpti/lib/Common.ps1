# Shared helpers: data folder, JSON state, findings, statistics.

function Test-PCOptiWindows {
    return ($env:OS -eq 'Windows_NT')
}

function Test-PCOptiAdmin {
    if (-not (Test-PCOptiWindows)) { return $false }
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Per-user data folder. Set $env:PCOPTI_DATA to override (used by tests).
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

# One row of a health or network report.
# Status: OK, Warn, Problem, Info, Unknown
function New-PCOptiFinding {
    param(
        [Parameter(Mandatory)][string]$Area,
        [Parameter(Mandatory)][string]$Check,
        [Parameter(Mandatory)][ValidateSet('OK', 'Warn', 'Problem', 'Info', 'Unknown')][string]$Status,
        [string]$Detail = '',
        [string]$Fix = ''
    )
    [pscustomobject]@{ Status = $Status; Area = $Area; Check = $Check; Detail = $Detail; Fix = $Fix }
}

# ---------- statistics ----------

# Linear-interpolated percentile (0-100).
function Get-PCOptiPercentile {
    param([Parameter(Mandatory)][AllowEmptyCollection()][double[]]$Values, [Parameter(Mandatory)][double]$Percentile)
    if ($Values.Count -eq 0) { return [double]::NaN }
    $sorted = $Values | Sort-Object
    if ($sorted.Count -eq 1) { return [double]$sorted[0] }
    $rank = ($Percentile / 100.0) * ($sorted.Count - 1)
    $lo = [math]::Floor($rank)
    $hi = [math]::Ceiling($rank)
    return [double]($sorted[$lo] + ($sorted[$hi] - $sorted[$lo]) * ($rank - $lo))
}

function Get-PCOptiMean {
    param([Parameter(Mandatory)][AllowEmptyCollection()][double[]]$Values)
    if ($Values.Count -eq 0) { return [double]::NaN }
    return [double](($Values | Measure-Object -Average).Average)
}

# Mean absolute difference between consecutive samples (the usual "jitter").
function Get-PCOptiJitter {
    param([Parameter(Mandatory)][AllowEmptyCollection()][double[]]$Values)
    if ($Values.Count -lt 2) { return 0.0 }
    $sum = 0.0
    for ($i = 1; $i -lt $Values.Count; $i++) { $sum += [math]::Abs($Values[$i] - $Values[$i - 1]) }
    return $sum / ($Values.Count - 1)
}
