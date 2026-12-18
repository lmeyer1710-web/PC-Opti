use crate::powershell::{self, quote};
use pcopti_core::parse;
use serde::{Deserialize, Serialize};

#[derive(Serialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct RestorePoint {
    pub id: String,
    pub created: String,
    pub description: String,
    #[serde(rename = "type")]
    pub kind: &'static str,
    pub size_mb: u32,
}

#[derive(Deserialize, Debug)]
#[serde(rename_all = "PascalCase")]
struct Raw {
    sequence_number: u32,
    description: String,
    creation_time: String,
}

fn kind(description: &str) -> &'static str {
    if description.contains("Scheduled") {
        "Daily"
    } else if description.starts_with("PC-Opti: before") || description.starts_with("Before") {
        "Before change"
    } else {
        "Manual"
    }
}

pub fn list() -> Result<Vec<RestorePoint>, String> {
    let out = powershell::run("@(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Select-Object SequenceNumber,Description,CreationTime) | ConvertTo-Json -Compress")?;
    if out.is_empty() || out == "null" {
        return Ok(vec![]);
    }
    // One item serializes as an object, several as an array.
    let raws: Vec<Raw> = serde_json::from_str::<Vec<Raw>>(&out).or_else(|_| serde_json::from_str::<Raw>(&out).map(|r| vec![r])).map_err(|e| format!("Could not read restore points: {e}"))?;
    let mut v: Vec<RestorePoint> = raws
        .into_iter()
        .map(|r| RestorePoint {
            id: r.sequence_number.to_string(),
            created: parse::wmi_time(&r.creation_time).unwrap_or(r.creation_time),
            kind: kind(&r.description),
            description: r.description,
            size_mb: 0,
        })
        .collect();
    v.sort_by(|a, b| b.created.cmp(&a.created));
    Ok(v)
}

/// Windows normally refuses a second restore point within 24 hours, silently. The limit is
/// lifted for this one call and the previous setting is put back afterwards.
pub fn create(description: &str) -> Result<(), String> {
    let script = format!(
        r#"$k='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
$old=(Get-ItemProperty $k -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue).SystemRestorePointCreationFrequency
Set-ItemProperty $k -Name SystemRestorePointCreationFrequency -Value 0 -Type DWord
try {{
  Checkpoint-Computer -Description {} -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
}} finally {{
  if ($null -eq $old) {{ Remove-ItemProperty $k -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue }}
  else {{ Set-ItemProperty $k -Name SystemRestorePointCreationFrequency -Value $old -Type DWord }}
}}"#,
        quote(description)
    );
    powershell::run(&script).map(|_| ()).map_err(|e| {
        if e.to_lowercase().contains("disabled") || e.to_lowercase().contains("system restore") {
            "System Protection is off for C:. Turn it on in Windows Settings > System > About > System protection, then try again.".to_string()
        } else {
            e
        }
    })
}

/// Restarts Windows and rolls system settings back to the given point. Only called after the confirmation dialog.
pub fn restore(sequence: &str) -> Result<(), String> {
    let n: u32 = sequence.parse().map_err(|_| "Not a restore point number".to_string())?;
    powershell::run(&format!("Restore-Computer -RestorePoint {n} -Confirm:$false")).map(|_| ())
}
