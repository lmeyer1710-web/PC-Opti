use crate::powershell;
use pcopti_core::parse;
use serde::{Deserialize, Deserializer, Serialize};

/// Windows reports "no value" as null; a plain default only covers a missing field, so every
/// field that can come back null goes through this.
fn nz<'de, D: Deserializer<'de>, T: Deserialize<'de> + Default>(d: D) -> Result<T, D::Error> {
    Ok(Option::<T>::deserialize(d)?.unwrap_or_default())
}

/// PowerShell turns a one-item list into a bare object in some cases, and an empty one into null.
fn many<'de, D: Deserializer<'de>, T: Deserialize<'de>>(d: D) -> Result<Vec<T>, D::Error> {
    #[derive(Deserialize)]
    #[serde(untagged)]
    enum OneOrMany<T> {
        Many(Vec<T>),
        One(T),
    }
    Ok(match Option::<OneOrMany<T>>::deserialize(d)? {
        Some(OneOrMany::Many(v)) => v,
        Some(OneOrMany::One(x)) => vec![x],
        None => vec![],
    })
}

#[derive(Serialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct SystemInfo {
    pub cpu: String,
    pub gpu: String,
    pub ram_gb: u32,
    pub ram_type: String,
    pub ram_speed: u32,
    pub windows: String,
    pub gpu_driver: String,
    pub chipset_driver: String,
    pub power_plan: String,
}

#[derive(Deserialize, Default, Debug)]
#[serde(rename_all = "PascalCase", default)]
pub struct Gpu {
    #[serde(deserialize_with = "nz")]
    pub name: String,
    #[serde(deserialize_with = "nz")]
    pub adapter_compatibility: String,
    #[serde(deserialize_with = "nz")]
    pub driver_version: String,
    #[serde(deserialize_with = "nz")]
    pub driver_date: String,
    #[serde(deserialize_with = "nz")]
    pub current_refresh_rate: u32,
    #[serde(deserialize_with = "nz")]
    pub max_refresh_rate: u32,
    #[serde(deserialize_with = "nz")]
    pub current_horizontal_resolution: u32,
    #[serde(deserialize_with = "nz")]
    pub current_vertical_resolution: u32,
}

#[derive(Deserialize, Default, Debug)]
#[serde(rename_all = "PascalCase", default)]
pub struct Dimm {
    #[serde(deserialize_with = "nz")]
    pub speed: u32,
    #[serde(deserialize_with = "nz")]
    pub configured_clock_speed: u32,
    #[serde(rename = "SMBIOSMemoryType", deserialize_with = "nz")]
    pub smbios_memory_type: u32,
    #[serde(deserialize_with = "nz")]
    pub capacity: u64,
}

/// Everything the app reads about the machine, from one PowerShell call (they are slow to start).
#[derive(Deserialize, Default, Debug)]
#[serde(default)]
pub struct Raw {
    #[serde(deserialize_with = "nz")]
    pub cpu: String,
    pub gpu: Option<Gpu>,
    #[serde(deserialize_with = "many")]
    pub mem: Vec<Dimm>,
    #[serde(deserialize_with = "nz")]
    pub caption: String,
    #[serde(deserialize_with = "nz")]
    pub build: u32,
    #[serde(deserialize_with = "nz")]
    pub display_version: String,
    #[serde(deserialize_with = "nz")]
    pub plan: String,
    #[serde(deserialize_with = "nz")]
    pub free_bytes: u64,
    #[serde(deserialize_with = "nz")]
    pub used_bytes: u64,
    /// Memory Integrity (HVCI) is running right now.
    pub hvci: Option<bool>,
    /// State of AMD's 3D V-Cache Performance Optimizer service, "" when it isn't installed.
    #[serde(deserialize_with = "nz")]
    pub vcache_svc: String,
    /// The dedicated GPU's MSISupported override: Some(1) on, Some(0) forced off, None = driver default.
    pub gpu_msi: Option<u32>,
}

const SCRIPT: &str = r#"
$adapters = @(Get-CimInstance Win32_VideoController | Where-Object { $_.AdapterCompatibility -notmatch 'Microsoft' })
# Ryzen chips have built-in graphics too: prefer the dedicated card, then whichever drives a display.
$gpuObj = ($adapters | Where-Object { $_.Name -match 'NVIDIA|Radeon RX|Radeon PRO|Arc' } | Select-Object -First 1)
if (-not $gpuObj) { $gpuObj = ($adapters | Where-Object { $_.CurrentRefreshRate } | Select-Object -First 1) }
if (-not $gpuObj) { $gpuObj = ($adapters | Select-Object -First 1) }
$gpu = $gpuObj | Select-Object Name,AdapterCompatibility,DriverVersion,@{n='DriverDate';e={ if ($_.DriverDate) { $_.DriverDate.ToString('yyyy-MM-dd') } else { '' } }},CurrentRefreshRate,MaxRefreshRate,CurrentHorizontalResolution,CurrentVerticalResolution
$mem = @(Get-CimInstance Win32_PhysicalMemory | Select-Object Speed,ConfiguredClockSpeed,SMBIOSMemoryType,Capacity)
$os = Get-CimInstance Win32_OperatingSystem
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$c = Get-PSDrive C
[pscustomobject]@{
  cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim()
  gpu = $gpu; mem = $mem
  caption = ($os.Caption -replace '^Microsoft ','')
  build = [int]$os.BuildNumber
  display_version = [string]$cv.DisplayVersion
  plan = (powercfg /getactivescheme | Out-String)
  free_bytes = [uint64]$c.Free; used_bytes = [uint64]$c.Used
  hvci = $(try { [bool](@((Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction Stop).SecurityServicesRunning) -contains 2) } catch { $null })
  vcache_svc = [string](Get-Service -Name amd3dvcacheSvc -ErrorAction SilentlyContinue).Status
  gpu_msi = $(try {
    if ($gpuObj.PNPDeviceID) { $v = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Enum\$($gpuObj.PNPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties" -ErrorAction SilentlyContinue).MSISupported; if ($null -ne $v) { [uint32]$v } else { $null } } else { $null }
  } catch { $null })
} | ConvertTo-Json -Depth 4 -Compress
"#;

pub fn read_raw() -> Result<Raw, String> {
    let out = powershell::run(SCRIPT)?;
    serde_json::from_str(&out).map_err(|e| format!("Could not read the system report: {e}"))
}

pub fn info(raw: &Raw) -> SystemInfo {
    let gpu = raw.gpu.as_ref();
    let nvidia = gpu.is_some_and(|g| g.adapter_compatibility.to_lowercase().contains("nvidia"));
    let total: u64 = raw.mem.iter().map(|m| m.capacity).sum();
    let first = raw.mem.first();
    SystemInfo {
        cpu: raw.cpu.clone(),
        gpu: gpu.map_or("No dedicated GPU found".into(), |g| g.name.clone()),
        ram_gb: (total as f64 / 1_073_741_824.0).round() as u32,
        ram_type: first.map_or("RAM".into(), |m| parse::memory_type(m.smbios_memory_type).into()),
        ram_speed: first.map_or(0, |m| if m.configured_clock_speed > 0 { m.configured_clock_speed } else { m.speed }),
        windows: parse::windows_name(&raw.caption, &raw.display_version, raw.build),
        gpu_driver: gpu.map_or("–".into(), |g| parse::gpu_driver_version(nvidia, &g.driver_version)),
        chipset_driver: "–".into(),
        power_plan: parse::power_plan(&raw.plan).unwrap_or_else(|| "Unknown".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// What PowerShell really sends when Windows has no value: nulls, a lone object instead of a list.
    #[test]
    fn null_fields_and_lone_objects_still_parse() {
        let json = r#"{"cpu":"AMD Ryzen 7 9800X3D 8-Core Processor","gpu":{"Name":"NVIDIA GeForce RTX 5080","AdapterCompatibility":"NVIDIA","DriverVersion":"32.0.15.8129","DriverDate":null,"CurrentRefreshRate":null,"MaxRefreshRate":null,"CurrentHorizontalResolution":null,"CurrentVerticalResolution":null},
          "mem":{"Speed":6000,"ConfiguredClockSpeed":null,"SMBIOSMemoryType":34,"Capacity":17179869184},"caption":"Microsoft Windows 11 Pro","build":26200,"display_version":"25H2","plan":"Power Scheme GUID: x  (Balanced)","free_bytes":1,"used_bytes":2,"hvci":null,"vcache_svc":null,"gpu_msi":null}"#;
        let raw: Raw = serde_json::from_str(json).unwrap();
        assert_eq!(raw.mem.len(), 1);
        assert_eq!(raw.mem[0].configured_clock_speed, 0);
        assert_eq!(raw.gpu.as_ref().unwrap().current_refresh_rate, 0);
        // And the health checks run on it without panicking.
        let found = crate::health::findings(&raw, 5, "2026-12-21");
        assert!(found.iter().any(|f| f.id == "ram-speed"));
        let empty: Raw = serde_json::from_str(r#"{"cpu":"x","gpu":null,"mem":null}"#).unwrap();
        assert!(empty.mem.is_empty());
        let _ = crate::health::findings(&empty, 0, "2026-12-21");
    }
}
