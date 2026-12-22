<#
Builds known-upscalers.json (and known-upscalers.sources.json) from the vendors' own public repositories.
Run on Windows (the "Known upscalers" workflow does), because the signature check uses Windows' own trust
store: Get-AuthenticodeSignature must say Valid, and the signer must be exactly the vendor listed here.
A file that fails any check stops the run; nothing is skipped silently.

  pwsh scripts/gen-known-upscalers.ps1 -WorkDir <empty dir> -OutDir <dir>

To add a version, add a line to $Catalog (repository, tag, folder, files, signer), run the workflow, review the diff.
#>
param([Parameter(Mandatory)][string]$WorkDir, [Parameter(Mandatory)][string]$OutDir)
$ErrorActionPreference = 'Stop'

# Same kinds as pcopti_core::upscalers::kind_of.
$Kinds = @{
  'nvngx_dlss.dll' = 'dlss-super-resolution'; 'nvngx_dlssg.dll' = 'dlss-frame-generation'; 'nvngx_dlssd.dll' = 'dlss-ray-reconstruction'
  'amd_fidelityfx_dx12.dll' = 'fsr-dx12'; 'amd_fidelityfx_vk.dll' = 'fsr-vk'; 'libxess.dll' = 'xess'
}
# (PowerShell variable names are case-insensitive: keep the catalog and the results under different names.)
# AMD's certificate names the organisation "Advanced Micro Devices" (no "Inc.").
$Catalog = @(
  @{ Url = 'https://github.com/NVIDIA/DLSS'; Tag = 'v310.9.16'; Dir = 'lib/Windows_x86_64/rel'; Files = 'nvngx_dlss.dll', 'nvngx_dlssg.dll', 'nvngx_dlssd.dll'; Signer = 'NVIDIA Corporation' }
  @{ Url = 'https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK'; Tag = 'v1.1.4'; Dir = 'PrebuiltSignedDLL'; Files = 'amd_fidelityfx_dx12.dll', 'amd_fidelityfx_vk.dll'; Signer = 'Advanced Micro Devices' }
  @{ Url = 'https://github.com/intel/xess'; Tag = 'v3.0.2'; Dir = 'bin'; Files = 'libxess.dll'; Signer = 'Intel Corporation' }
)

if (Test-Path $WorkDir) { if (Get-ChildItem $WorkDir -Force) { throw 'WorkDir must be empty' } } else { New-Item -ItemType Directory $WorkDir | Out-Null }
New-Item -ItemType Directory -Force $OutDir | Out-Null
$entries = @(); $provenance = @()
foreach ($s in $Catalog) {
  $dest = Join-Path $WorkDir ($s.Url.Split('/')[-1])
  git clone -q --depth 1 --branch $s.Tag $s.Url $dest
  if ($LASTEXITCODE) { throw "clone failed: $($s.Url)" }
  $commit = (git -C $dest rev-parse HEAD).Trim()
  foreach ($name in $s.Files) {
    $path = Join-Path $dest "$($s.Dir)/$name"
    $sig = Get-AuthenticodeSignature -LiteralPath $path
    if ($sig.Status -ne 'Valid') { throw "${name}: signature is $($sig.Status): $($sig.StatusMessage)" }
    $org = ($sig.SignerCertificate.Subject -split ',\s*' | Where-Object { $_ -like 'O=*' } | Select-Object -First 1) -replace '^O=', '' -replace '^"|"$', ''
    if ($org -ne $s.Signer) { throw "${name}: signed by '$org', expected '$($s.Signer)'" }
    $sha = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLower()
    $v = (Get-Item -LiteralPath $path).VersionInfo
    $ver = '{0}.{1}.{2}.{3}' -f $v.FileMajorPart, $v.FileMinorPart, $v.FileBuildPart, $v.FilePrivatePart
    $entries += [ordered]@{ kind = $Kinds[$name]; version = $ver; sha256 = $sha; source = "$($s.Url)/blob/$($s.Tag)/$($s.Dir)/$name"; added = (Get-Date -Format 'yyyy-MM-dd') }
    $provenance += [ordered]@{ file = $name; version = $ver; sha256 = $sha; signer = $org; thumbprint = $sig.SignerCertificate.Thumbprint; repository = $s.Url; tag = $s.Tag; commit = $commit; path = "$($s.Dir)/$name" }
    Write-Host "ok  $name $ver $org"
  }
}
$entries = $entries | Sort-Object { $_.kind }, { $_.version }
ConvertTo-Json -InputObject @($entries) -Depth 4 | Set-Content -Encoding utf8NoBOM (Join-Path $OutDir 'known-upscalers.json')
ConvertTo-Json -InputObject @($provenance) -Depth 4 | Set-Content -Encoding utf8NoBOM (Join-Path $OutDir 'known-upscalers.sources.json')
