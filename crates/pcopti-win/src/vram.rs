//! Reads how much graphics memory is in use on the whole PC (read-only). Not one program's counter.

use pcopti_core::vram::{parse, VramView};

/// "U <bytes>" per adapter from the adapter-level performance data, and "T <bytes>" per adapter from the display
/// driver's registry record of installed memory. Nothing is written.
const SCRIPT: &str = r#"
try {
  # The WMI class has the same numbers as the "GPU Adapter Memory" counter and works on any Windows language.
  $s = Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUAdapterMemory -ErrorAction Stop
  foreach ($x in $s) { 'U ' + [uint64]$x.DedicatedUsage }
} catch { }
try {
  $cls = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
  foreach ($k in (Get-ChildItem $cls -ErrorAction Stop | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
    $v = (Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue).'HardwareInformation.qwMemorySize'
    if ($null -ne $v) { 'T ' + [uint64]$v }
  }
} catch { }
"#;

pub fn read() -> Result<VramView, String> {
    Ok(parse(&crate::powershell::run(SCRIPT)?))
}
