# Upscaler updater: finds the DLSS / FSR / XeSS DLLs in your games and swaps in a
# newer version (from another game on your PC, or a file you pick), like DLSS Swapper.
# Only DLLs validly signed by NVIDIA, AMD or Intel are used. Originals are backed up.
# Games with anti-cheat are refused: modified game files can get you banned.

$script:UpscalerKinds = [ordered]@{
    'nvngx_dlss.dll'          = @{ Kind = 'DLSS Super Resolution'; Signer = 'NVIDIA' }
    'nvngx_dlssg.dll'         = @{ Kind = 'DLSS Frame Generation'; Signer = 'NVIDIA' }
    'nvngx_dlssd.dll'         = @{ Kind = 'DLSS Ray Reconstruction'; Signer = 'NVIDIA' }
    'amd_fidelityfx_dx12.dll' = @{ Kind = 'FSR 3.1+ (DirectX 12)'; Signer = 'Advanced Micro Devices' }
    'amd_fidelityfx_vk.dll'   = @{ Kind = 'FSR 3.1+ (Vulkan)'; Signer = 'Advanced Micro Devices' }
    'libxess.dll'             = @{ Kind = 'XeSS'; Signer = 'Intel' }
}

function Get-PCOptiDllVersion {
    param([Parameter(Mandatory)][string]$Path)
    $v = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
    return New-Object Version ([int]$v.FileMajorPart), ([int]$v.FileMinorPart), ([int]$v.FileBuildPart), ([int]$v.FilePrivatePart)
}

function Test-PCOptiDllSignature {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Signer)
    $sig = Get-AuthenticodeSignature -FilePath $Path
    return ($sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match [regex]::Escape($Signer))
}

function Get-PCOptiUpscalerSourceDir { Get-PCOptiPath 'tools\upscalers' }

# Every upscaler DLL in your games (and in PC-Opti's own collection).
function Get-PCOptiUpscalerDll {
    [CmdletBinding()]
    param([string[]]$ExtraFolders = @())
    $updates = @(@(Read-PCOptiJson -Path (Get-PCOptiPath 'upscalers.json') -Default @()) | Where-Object { $_ })
    foreach ($game in (Get-PCOptiGameFolder -ExtraFolders $ExtraFolders)) {
        $found = @()
        foreach ($name in $script:UpscalerKinds.Keys) {
            $found += @(Get-ChildItem -Path $game -Filter $name -Recurse -Depth 6 -File -ErrorAction SilentlyContinue)
        }
        if (-not $found) { continue }
        $ac = @(Find-PCOptiAntiCheat -GameFolder $found[0].DirectoryName -GameRoot $game)
        foreach ($f in $found) {
            [pscustomobject]@{
                Game = Split-Path $game -Leaf
                Kind = $script:UpscalerKinds[$f.Name.ToLower()].Kind
                File = $f.Name.ToLower()
                Version = [string](Get-PCOptiDllVersion -Path $f.FullName)
                AntiCheat = ($ac -join ', ')
                Swapped = [bool]($updates | Where-Object { $_.Path -eq $f.FullName })
                Path = $f.FullName
            }
        }
    }
}

# Newest signed copy of each DLL type found on this PC.
function Get-PCOptiUpscalerNewest {
    param([object[]]$Dlls = @())
    $candidates = @($Dlls | ForEach-Object { [pscustomobject]@{ File = $_.File; Path = $_.Path; Version = [version]$_.Version } })
    $src = Get-PCOptiUpscalerSourceDir
    if (Test-Path $src) {
        foreach ($f in (Get-ChildItem $src -Recurse -File -Filter *.dll)) {
            if ($script:UpscalerKinds.Contains($f.Name.ToLower())) {
                $candidates += [pscustomobject]@{ File = $f.Name.ToLower(); Path = $f.FullName; Version = (Get-PCOptiDllVersion -Path $f.FullName) }
            }
        }
    }
    $newest = @{}
    foreach ($group in ($candidates | Group-Object File)) {
        $signer = $script:UpscalerKinds[$group.Name].Signer
        foreach ($c in ($group.Group | Sort-Object Version -Descending)) {
            if (Test-PCOptiDllSignature -Path $c.Path -Signer $signer) { $newest[$group.Name] = $c; break }
        }
    }
    return $newest
}

# Games whose upscaler DLL is older than the newest signed copy on this PC.
function Get-PCOptiUpscalerUpdate {
    [CmdletBinding()]
    param([object[]]$Dlls)
    if (-not $PSBoundParameters.ContainsKey('Dlls')) { $Dlls = @(Get-PCOptiUpscalerDll) }
    $newest = Get-PCOptiUpscalerNewest -Dlls $Dlls
    foreach ($d in $Dlls) {
        $n = $newest[$d.File]
        $d | Add-Member -Force Newest $(if ($n) { [string]$n.Version } else { '' })
        $d | Add-Member -Force NewestPath $(if ($n) { $n.Path } else { '' })
        $d | Add-Member -Force UpdateAvailable ([bool]($n -and $n.Version -gt [version]$d.Version -and -not $d.AntiCheat))
        $d
    }
}

# Adds a DLL you downloaded (e.g. from NVIDIA or TechPowerUp) to PC-Opti's collection.
function Add-PCOptiUpscalerSource {
    param([Parameter(Mandatory)][string]$Path)
    $name = (Split-Path $Path -Leaf).ToLower()
    if (-not $script:UpscalerKinds.Contains($name)) { throw "PC-Opti only handles $($script:UpscalerKinds.Keys -join ', ')." }
    $signer = $script:UpscalerKinds[$name].Signer
    if (-not (Test-PCOptiDllSignature -Path $Path -Signer $signer)) { throw "$name isn't validly signed by $signer, so PC-Opti won't use it." }
    $ver = Get-PCOptiDllVersion -Path $Path
    $dir = Join-Path (Get-PCOptiUpscalerSourceDir) "$name-$ver"
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    Copy-Item $Path (Join-Path $dir $name) -Force
    return [pscustomobject]@{ File = $name; Version = [string]$ver }
}

function Update-PCOptiUpscaler {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$SourcePath)
    $name = (Split-Path $Path -Leaf).ToLower()
    if ((Split-Path $SourcePath -Leaf).ToLower() -ne $name) { throw 'The new DLL must have the same file name as the one it replaces.' }
    if (-not $script:UpscalerKinds.Contains($name)) { throw "Unknown upscaler DLL $name." }
    $signer = $script:UpscalerKinds[$name].Signer
    if (-not (Test-PCOptiDllSignature -Path $SourcePath -Signer $signer)) { throw "The new DLL isn't validly signed by $signer." }
    $ac = @(Find-PCOptiAntiCheat -GameFolder (Split-Path $Path))
    if ($ac) { throw "This game has anti-cheat ($($ac -join ', ')). Swapping its DLLs could get you banned, so PC-Opti won't do it." }
    $backup = "$Path.pcopti-orig"
    if (-not (Test-Path $backup)) { Copy-Item $Path $backup -Force }
    Copy-Item $SourcePath $Path -Force
    $log = @(@(Read-PCOptiJson -Path (Get-PCOptiPath 'upscalers.json') -Default @()) | Where-Object { $_ -and $_.Path -ne $Path })
    $log += [pscustomobject]@{ Path = $Path; Backup = $backup; NewVersion = [string](Get-PCOptiDllVersion -Path $Path); When = (Get-Date).ToString('s') }
    Write-PCOptiJson -Path (Get-PCOptiPath 'upscalers.json') -InputObject @($log)
    Write-PCOptiLog "upscaler $name updated in $(Split-Path $Path)"
}

function Restore-PCOptiUpscaler {
    param([Parameter(Mandatory)][string]$Path)
    $backup = "$Path.pcopti-orig"
    if (-not (Test-Path $backup)) { throw 'No original saved for this DLL.' }
    Copy-Item $backup $Path -Force
    Remove-Item $backup -Force
    $log = @(@(Read-PCOptiJson -Path (Get-PCOptiPath 'upscalers.json') -Default @()) | Where-Object { $_ -and $_.Path -ne $Path })
    Write-PCOptiJson -Path (Get-PCOptiPath 'upscalers.json') -InputObject @($log)
    Write-PCOptiLog "upscaler restored in $(Split-Path $Path)"
}
