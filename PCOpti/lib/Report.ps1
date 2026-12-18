# HTML report for health and network findings.

function ConvertTo-PCOptiHtml {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Findings, [string]$Title = 'PCOpti report')
    $enc = { param($s) [System.Net.WebUtility]::HtmlEncode([string]$s) }
    $colors = @{ OK = '#1f9d55'; Warn = '#d97706'; Problem = '#dc2626'; Info = '#2563eb'; Unknown = '#6b7280' }
    $rows = foreach ($f in $Findings) {
        "<tr><td><span class='pill' style='background:$($colors[$f.Status])'>$(& $enc $f.Status)</span></td><td>$(& $enc $f.Area)</td><td>$(& $enc $f.Check)</td><td>$(& $enc $f.Detail)</td><td>$(& $enc $f.Fix)</td></tr>"
    }
    $counts = ($Findings | Group-Object Status | ForEach-Object { "$($_.Count) $($_.Name)" }) -join ' &middot; '
    return @"
<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>$(& $enc $Title)</title>
<style>
body{font-family:Segoe UI,system-ui,sans-serif;margin:32px;color:#111;background:#fafafa}
h1{margin:0 0 4px}p.sub{color:#555;margin:0 0 20px}
table{border-collapse:collapse;width:100%;background:#fff;box-shadow:0 1px 3px rgba(0,0,0,.08)}
th,td{padding:10px 12px;border-bottom:1px solid #eee;text-align:left;vertical-align:top;font-size:14px}
th{background:#f3f4f6;font-weight:600}.pill{color:#fff;border-radius:10px;padding:2px 10px;font-size:12px;font-weight:600}
</style></head><body>
<h1>$(& $enc $Title)</h1><p class="sub">$(Get-Date -Format 'yyyy-MM-dd HH:mm') &middot; $env:COMPUTERNAME &middot; $counts</p>
<table><tr><th>Status</th><th>Area</th><th>Check</th><th>Details</th><th>How to fix</th></tr>
$($rows -join "`n")
</table></body></html>
"@
}

function Save-PCOptiReport {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Findings, [string]$Title = 'PCOpti health report', [switch]$Open)
    $path = Get-PCOptiPath ("reports\report-{0:yyyyMMdd-HHmmss}.html" -f (Get-Date))
    $dir = Split-Path $path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    ConvertTo-PCOptiHtml -Findings $Findings -Title $Title | Set-Content -Path $path -Encoding UTF8
    if ($Open) { Invoke-Item $path }
    return $path
}
