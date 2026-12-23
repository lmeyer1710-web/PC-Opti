<#
 Writes a CycloneDX 1.5 software bill of materials (JSON) listing every Rust crate in the app's build and every npm package
 in package-lock.json, with versions, package URLs and licence names where the registry gave them.
 Usage: pwsh scripts/make-sbom.ps1 -Version 0.9.4 -Out lathe-sbom.cdx.json
#>
param(
  [Parameter(Mandatory = $true)][string]$Version,
  [string]$Out = 'lathe-sbom.cdx.json'
)
$ErrorActionPreference = 'Stop'
$components = New-Object System.Collections.Generic.List[object]

$meta = cargo metadata --format-version 1 --locked --manifest-path src-tauri/Cargo.toml | ConvertFrom-Json
foreach ($p in $meta.packages) {
  if (-not $p.source) { continue }   # Lathe's own crates are the product, not dependencies
  $c = [ordered]@{ type = 'library'; name = $p.name; version = $p.version; purl = "pkg:cargo/$($p.name)@$($p.version)"; 'bom-ref' = "cargo:$($p.name)@$($p.version)" }
  if ($p.license) { $c.licenses = @(@{ expression = [string]$p.license }) }
  $components.Add($c)
}

$lock = Get-Content package-lock.json -Raw | ConvertFrom-Json
foreach ($prop in $lock.packages.PSObject.Properties) {
  if (-not $prop.Name -or -not $prop.Value.version) { continue }   # the root entry has an empty name
  $name = $prop.Name -replace '^.*node_modules/', ''
  $c = [ordered]@{ type = 'library'; name = $name; version = $prop.Value.version; purl = "pkg:npm/$([uri]::EscapeDataString($name).Replace('%40','%40'))@$($prop.Value.version)"; 'bom-ref' = "npm:$name@$($prop.Value.version)" }
  if ($prop.Value.license) { $c.licenses = @(@{ license = @{ id = [string]$prop.Value.license } }) }
  $components.Add($c)
}

$bom = [ordered]@{
  bomFormat = 'CycloneDX'; specVersion = '1.5'; version = 1
  metadata = [ordered]@{ component = [ordered]@{ type = 'application'; name = 'Lathe'; version = $Version }; tools = @(@{ name = 'scripts/make-sbom.ps1' }) }
  components = @($components | Sort-Object { $_['bom-ref'] } -Unique)
}
$bom | ConvertTo-Json -Depth 8 | Set-Content -Encoding utf8 $Out
Write-Host "wrote $Out with $($bom.components.Count) components"
