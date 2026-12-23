<#
 Writes latest.json: what an updater needs to find and check the newest installer without asking the GitHub API.
 Works unsigned: while no <installer>.sig exists the "signature" field is null and "signed" is false. Once the release
 workflow signs the installers (LATHE_SIGNING_KEY), the same script fills in the signature (hex) and sets "signed": true.
 The signed message format is documented in docs/signed-updates.md; this file only carries the signature, it adds no trust:
 the installer's own SHA-256 and signature are what get verified.
 Usage: pwsh scripts/make-update-manifest.ps1 -Tag v0.9.5 -Repo owner/name -Out latest.json -Installer a.exe, b.msi
#>
param(
  [Parameter(Mandatory = $true)][string]$Tag,
  [Parameter(Mandatory = $true)][string]$Repo,
  [Parameter(Mandatory = $true)][string[]]$Installer,
  [string]$Out = 'latest.json'
)
$ErrorActionPreference = 'Stop'
$files = foreach ($path in $Installer) {
  $f = Get-Item -LiteralPath $path
  $sigPath = "$($f.FullName).sig"
  $sig = $null
  if (Test-Path -LiteralPath $sigPath) {
    $sig = (([System.IO.File]::ReadAllBytes($sigPath)) | ForEach-Object { $_.ToString('x2') }) -join ''
  }
  [ordered]@{
    name      = $f.Name
    url       = "https://github.com/$Repo/releases/download/$Tag/$([uri]::EscapeDataString($f.Name))"
    size      = $f.Length
    sha256    = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLower()
    signature = $sig
  }
}
$manifest = [ordered]@{
  schema   = 1
  version  = ($Tag -replace '^v', '')
  tag      = $Tag
  signed   = [bool](@($files | Where-Object { $_.signature }).Count -eq @($files).Count -and @($files).Count -gt 0)
  files    = @($files)
}
$manifest | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 $Out
Write-Host "wrote $Out (signed: $($manifest.signed), files: $(@($files).Count))"
