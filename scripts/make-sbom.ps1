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

# -AsHashTable: the lockfile's root entry has an empty property name, which a plain object cannot hold.
$lock = Get-Content package-lock.json -Raw | ConvertFrom-Json -AsHashTable
foreach ($key in $lock['packages'].Keys) {
  $pkg = $lock['packages'][$key]
  if (-not $key -or -not $pkg['version']) { continue }   # the root entry has an empty name
  $name = $key -replace '^.*node_modules/', ''
  $c = [ordered]@{ type = 'library'; name = $name; version = $pkg['version']; purl = "pkg:npm/$([uri]::EscapeDataString($name).Replace('%2F','/'))@$($pkg['version'])"; 'bom-ref' = "npm:$name@$($pkg['version'])" }
  if ($pkg['license']) { $c.licenses = @(@{ license = @{ id = [string]$pkg['license'] } }) }
  $components.Add($c)
}

$bom = [ordered]@{
  bomFormat = 'CycloneDX'; specVersion = '1.5'; version = 1
  metadata = [ordered]@{ component = [ordered]@{ type = 'application'; name = 'Lathe'; version = $Version }; tools = @(@{ name = 'scripts/make-sbom.ps1' }) }
  components = @($components | Sort-Object { $_['bom-ref'] } -Unique)
}
$bom | ConvertTo-Json -Depth 8 | Set-Content -Encoding utf8 $Out
Write-Host "wrote $Out with $($bom.components.Count) components"
