# PC-Opti module loader.
$script:PCOptiManifest = Join-Path $PSScriptRoot 'PCOpti.psd1'
$script:PCOptiEntryScript = Join-Path (Split-Path $PSScriptRoot -Parent) 'PCOpti.ps1'

$lib = Join-Path $PSScriptRoot 'lib'
foreach ($file in 'Common', 'Tweaks', 'Health', 'FrameGen', 'Report', 'Benchmark', 'Profiles', 'Network', 'Fans', 'Upscalers', 'SystemTuning', 'Nvidia', 'Compat', 'Video', 'AutoOptimize', 'Claude', 'Gui') {
    . (Join-Path $lib "$file.ps1")
}

Export-ModuleMember -Function *-PCOpti*
