//! Reads Windows' own boot performance events (event 100, Microsoft-Windows-Diagnostics-Performance)
//! with PowerShell's `Get-WinEvent`. Read-only. The log may be unreadable for a standard user or
//! switched off; that is an error shown as such, never an empty "all fine".

use pcopti_core::boot_time::{build, parse, BootView};

const SCRIPT: &str = r#"
try {
  $ev = Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Diagnostics-Performance/Operational'; Id=100} -MaxEvents 40 -ErrorAction Stop
} catch {
  if ($_.Exception.Message -like '*No events were found*') { '[]'; exit 0 }
  throw
}
$out = foreach ($e in $ev) {
  $d = @{}
  ([xml]$e.ToXml()).Event.EventData.Data | ForEach-Object { $d[$_.Name] = $_.'#text' }
  [pscustomobject]@{ t = [DateTimeOffset]::new($e.TimeCreated.ToUniversalTime()).ToUnixTimeSeconds(); boot = $d['BootTime']; main = $d['MainPathBootTime']; post = $d['BootPostBootTime']; deg = $d['BootIsDegradation'] }
}
@($out) | ConvertTo-Json -Compress
"#;

pub fn read() -> Result<BootView, String> {
    let out = crate::powershell::run(SCRIPT).map_err(|e| format!("Windows' boot events could not be read: {e}"))?;
    Ok(build(parse(&out)?))
}
