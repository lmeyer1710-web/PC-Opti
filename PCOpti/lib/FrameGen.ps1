# Frame generation mod helper (Nukem9's dlssg-to-fsr3: https://github.com/Nukem9/dlssg-to-fsr3).
#
# It replaces DLSS Frame Generation with AMD FSR 3 frame generation, so RTX 20/30
# cards can use frame gen in games that support DLSS 3 Frame Gen. Expect a noticeable
# FPS gain, a bit more input lag and occasional visual glitches.
#
# NEVER use it in online games with anti-cheat: a modified DLL can get you banned.
# PC-Opti refuses to install it where it detects anti-cheat, but it cannot detect
# every online game, so the choice is yours.
#
# The mod's builds are on Nexus Mods (free account needed), so you download the
# zip yourself and PC-Opti installs it, with backups and one-click removal.

$script:FrameGenDownloadPage = 'https://www.nexusmods.com/site/mods/738?tab=files'
$script:FrameGenModDll = 'dlssg_to_fsr3_amd_is_better.dll'
$script:AntiCheatPatterns = @('EasyAntiCheat*', 'EAAntiCheat*', 'BattlEye', 'BEService*', 'BEClient*', 'vgc*', 'nProtect*', 'GameGuard*', 'xigncode*', 'PnkBstr*', 'mhyprot*', 'ACE-*', 'faceit*', 'EasyAntiCheat_EOS*')

function Get-PCOptiFrameGenEligibility {
    $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object Name)
    $rtx = $gpus | Where-Object { $_ -match 'RTX\s*(20|30)\d{2}' } | Select-Object -First 1
    $native = $gpus | Where-Object { $_ -match 'RTX\s*(40|50)\d{2}' } | Select-Object -First 1
    [pscustomobject]@{
        Eligible = [bool]$rtx
        Gpu = $(if ($rtx) { $rtx } elseif ($native) { $native } else { $gpus -join ', ' })
        Reason = $(if ($rtx) { 'RTX 20/30 card: the mod adds frame generation it does not have natively.' }
            elseif ($native) { 'RTX 40/50 card: you already have DLSS Frame Generation; you do not need this mod.' }
            else { 'The mod targets NVIDIA RTX 20/30 cards. (AMD/Intel users can look at OptiScaler instead.)' })
    }
}

# Best guess at a game's top folder from the folder holding its exe/DLLs.
function Get-PCOptiGameRoot {
    param([Parameter(Mandatory)][string]$Folder)
    if ($Folder -match '^(.*\\steamapps\\common\\[^\\]+)') { return $Matches[1] }
    $root = $Folder
    for ($i = 0; $i -lt 4; $i++) {
        $parent = Split-Path $root -Parent
        if (-not $parent) { break }
        if ((Split-Path $root -Leaf) -match '^(Binaries|bin|bin64|x64|Win64|WinGDK|Retail|Release)$') { $root = $parent } else { break }
    }
    return $root
}

# Returns the anti-cheat files/folders found for a game (empty = none found).
function Find-PCOptiAntiCheat {
    param([Parameter(Mandatory)][string]$GameFolder, [string]$GameRoot = '')
    if (-not $GameRoot) { $GameRoot = Get-PCOptiGameRoot -Folder $GameFolder }
    $places = @(@{ Path = $GameRoot; Depth = 4 })
    $up = $GameFolder
    for ($i = 0; $i -lt 3; $i++) { $up = Split-Path $up -Parent; if ($up) { $places += @{ Path = $up; Depth = 0 } } }
    $hits = foreach ($pl in $places) {
        if (-not (Test-Path $pl.Path)) { continue }
        foreach ($p in $script:AntiCheatPatterns) {
            Get-ChildItem -Path $pl.Path -Filter $p -Recurse -Depth $pl.Depth -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }
        }
    }
    return @($hits | Select-Object -Unique)
}

# Games that ship DLSS Frame Generation (nvngx_dlssg.dll) and so work with the mod.
function Get-PCOptiFrameGenGame {
    [CmdletBinding()]
    param([string[]]$ExtraFolders = @())
    $folders = @()
    foreach ($lib in (Get-PCOptiGameLibrary)) {
        if ($lib.Store -eq 'Steam') {
            $common = Join-Path $lib.Path 'steamapps\common'
            if (Test-Path $common) { $folders += @(Get-ChildItem $common -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName) }
        }
        else { $folders += $lib.Path }
    }
    $folders += $ExtraFolders
    $installs = @(Get-PCOptiFrameGenInstall)
    foreach ($f in ($folders | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique)) {
        $dll = Get-ChildItem -Path $f -Filter 'nvngx_dlssg.dll' -Recurse -Depth 6 -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $dll) { continue }
        $target = $dll.DirectoryName
        $ac = @(Find-PCOptiAntiCheat -GameFolder $target -GameRoot $f)
        [pscustomobject]@{
            Game = Split-Path $f -Leaf
            Folder = $target
            AntiCheat = $(if ($ac) { $ac -join ', ' } else { '' })
            Installed = [bool]($installs | Where-Object { $_.Folder -eq $target })
        }
    }
}

function Get-PCOptiFrameGenInstall {
    @(Read-PCOptiJson -Path (Get-PCOptiPath 'framegen.json') -Default @()) | Where-Object { $_ }
}

function Open-PCOptiFrameGenDownload { Start-Process $script:FrameGenDownloadPage }

# Installs the mod from the zip you downloaded into a game's folder (where
# nvngx_dlssg.dll lives). Existing files are backed up; Uninstall restores them.
function Install-PCOptiFrameGenMod {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$GameFolder,
        [Parameter(Mandatory)][string]$ArchivePath,
        [switch]$IgnoreAntiCheat   # for single-player games with dormant anti-cheat files; you accept the risk
    )
    if (-not (Test-Path (Join-Path $GameFolder 'nvngx_dlssg.dll'))) { throw "This folder has no nvngx_dlssg.dll, so the game doesn't support DLSS Frame Generation and the mod won't work." }
    $ac = @(Find-PCOptiAntiCheat -GameFolder $GameFolder)
    if ($ac -and -not $IgnoreAntiCheat) { throw "Anti-cheat found ($($ac -join ', ')). Installing the mod could get your account banned, so PC-Opti won't do it." }
    if (Get-PCOptiFrameGenInstall | Where-Object { $_.Folder -eq $GameFolder }) { throw 'The mod is already installed in this game. Remove it first to reinstall.' }

    $work = Join-Path ([IO.Path]::GetTempPath()) ("pcopti-fg-{0}" -f [guid]::NewGuid())
    New-Item -ItemType Directory -Path $work -Force | Out-Null
    try {
        if ($ArchivePath -match '\.zip$') { Expand-Archive -Path $ArchivePath -DestinationPath $work -Force }
        else { throw 'Pick the .zip file you downloaded from Nexus Mods (extract .7z/.rar files to a folder first and pick the DLL inside).' }
        $mod = Get-ChildItem $work -Recurse -Filter $script:FrameGenModDll | Select-Object -First 1
        if (-not $mod) { throw "That zip doesn't contain $script:FrameGenModDll. Download the main dlssg-to-fsr3 file from Nexus Mods." }
        # Prefer the wrapper already named version.dll; otherwise use nvngx.dll renamed to version.dll
        # (supported since 0.81 and avoids the registry signature-override step).
        $wrapper = Get-ChildItem $work -Recurse -Filter 'version.dll' | Select-Object -First 1
        if (-not $wrapper) { $wrapper = Get-ChildItem $work -Recurse -Filter 'nvngx.dll' | Select-Object -First 1 }
        if (-not $wrapper) { throw "That zip doesn't contain the nvngx.dll/version.dll wrapper. Use the 'universal' build." }

        $backupDir = Join-Path $GameFolder '.pcopti-backup'
        $files = @(@{ Source = $mod.FullName; Name = $script:FrameGenModDll }, @{ Source = $wrapper.FullName; Name = 'version.dll' })
        $record = [pscustomobject]@{ Folder = $GameFolder; When = (Get-Date).ToString('s'); Files = @(); Backups = @() }
        foreach ($f in $files) {
            $dest = Join-Path $GameFolder $f.Name
            if (Test-Path $dest) {
                if (-not (Test-Path $backupDir)) { New-Item -ItemType Directory -Path $backupDir -Force | Out-Null }
                Copy-Item $dest (Join-Path $backupDir $f.Name) -Force
                $record.Backups += $f.Name
            }
            Copy-Item $f.Source $dest -Force
            $record.Files += $f.Name
        }
        $all = @(Get-PCOptiFrameGenInstall) + $record
        Write-PCOptiJson -Path (Get-PCOptiPath 'framegen.json') -InputObject @($all)
        Write-PCOptiLog "frame gen mod installed in $GameFolder"
        return $record
    }
    finally { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
}

function Uninstall-PCOptiFrameGenMod {
    param([Parameter(Mandatory)][string]$GameFolder)
    $all = @(Get-PCOptiFrameGenInstall)
    $rec = $all | Where-Object { $_.Folder -eq $GameFolder } | Select-Object -First 1
    if (-not $rec) { throw 'PC-Opti did not install the mod in this folder.' }
    $backupDir = Join-Path $GameFolder '.pcopti-backup'
    foreach ($name in @($rec.Files)) { Remove-Item (Join-Path $GameFolder $name) -Force -ErrorAction SilentlyContinue }
    foreach ($name in @($rec.Backups)) { Copy-Item (Join-Path $backupDir $name) (Join-Path $GameFolder $name) -Force }
    foreach ($extra in 'dlssg_to_fsr3.log') { Remove-Item (Join-Path $GameFolder $extra) -Force -ErrorAction SilentlyContinue }
    if (Test-Path $backupDir) { Remove-Item $backupDir -Recurse -Force }
    Write-PCOptiJson -Path (Get-PCOptiPath 'framegen.json') -InputObject @($all | Where-Object { $_.Folder -ne $GameFolder })
    Write-PCOptiLog "frame gen mod removed from $GameFolder"
}

function Test-PCOptiFrameGen {
    $e = Get-PCOptiFrameGenEligibility
    if (-not $e.Eligible) { return }
    $games = @(Get-PCOptiFrameGenGame)
    $ok = @($games | Where-Object { -not $_.AntiCheat -and -not $_.Installed })
    if ($ok) {
        New-PCOptiFinding 'GPU' 'Frame generation mod' 'Info' "Your $($e.Gpu) can use the dlssg-to-fsr3 frame generation mod in: $(($ok | ForEach-Object Game) -join ', '). It can raise FPS noticeably, with a bit more input lag and occasional glitches." `
            'See the Frame gen tab. Never use it in online games with anti-cheat; a modified DLL can get you banned.'
    }
}
