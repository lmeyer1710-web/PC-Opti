//! Reads the installed graphics driver and BIOS. Read-only; nothing is downloaded or installed.

use pcopti_core::driver_view::{build, DriverView, Raw};

const SCRIPT: &str = r#"
$gpus = @(Get-CimInstance Win32_VideoController | Where-Object { $_.AdapterCompatibility -notmatch 'Microsoft' } | ForEach-Object {
  [pscustomobject]@{ name = [string]$_.Name; maker = [string]$_.AdapterCompatibility; driver_version = [string]$_.DriverVersion; driver_date = $(if ($_.DriverDate) { $_.DriverDate.ToString('yyyy-MM-dd') } else { '' }) }
})
$b = Get-CimInstance Win32_BIOS | Select-Object -First 1
$bb = Get-CimInstance Win32_BaseBoard | Select-Object -First 1
[pscustomobject]@{
  gpus = $gpus
  bios_vendor = [string]$b.Manufacturer; bios_version = [string]$b.SMBIOSBIOSVersion
  bios_date = $(if ($b.ReleaseDate) { $b.ReleaseDate.ToString('yyyy-MM-dd') } else { '' })
  board_maker = [string]$bb.Manufacturer; board_model = [string]$bb.Product
} | ConvertTo-Json -Depth 4 -Compress
"#;

pub fn read() -> Result<DriverView, String> {
    let out = crate::powershell::run(SCRIPT)?;
    // One adapter makes PowerShell write an object, not a list; accept both.
    let mut v: serde_json::Value = serde_json::from_str(&out).map_err(|e| format!("Could not read the driver report: {e}"))?;
    if let Some(g) = v.get_mut("gpus") {
        if g.is_object() {
            *g = serde_json::Value::Array(vec![g.take()]);
        } else if g.is_null() {
            *g = serde_json::Value::Array(vec![]);
        }
    }
    let raw: Raw = serde_json::from_value(v).map_err(|e| format!("Could not read the driver report: {e}"))?;
    let today = crate::now_local();
    Ok(build(&raw, &today[..10]))
}
