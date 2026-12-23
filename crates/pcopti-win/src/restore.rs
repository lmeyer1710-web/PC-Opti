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

/// Where the old restore point setting is recorded while it is lifted. Next to the app's other data.
fn marker() -> std::path::PathBuf {
    crate::powershell::fans_dir().parent().map(|p| p.join("restore-frequency.json")).unwrap_or_else(|| "restore-frequency.json".into())
}

/// Puts back the restore point setting if an earlier run was killed before it could. Run at every start.
pub fn repair() -> Result<(), String> {
    pcopti_core::restore_frequency::put_back(&mut crate::winreg_impl::WinRegistry, &marker())
}

/// Windows normally refuses a second restore point within 24 hours, silently. The limit is lifted for this one
/// call and the previous setting is put back afterwards. The old value is written to a marker file first, so a
/// killed process cannot leave it at 0: `repair` restores it at the next start.
pub fn create(description: &str) -> Result<(), String> {
    if description.trim().is_empty() || description.chars().count() > 100 || description.chars().any(|c| c.is_control()) {
        return Err("The restore point's name must be 1 to 100 characters on one line.".into());
    }
    let m = marker();
    pcopti_core::restore_frequency::lift(&mut crate::winreg_impl::WinRegistry, &m)?;
    let script = format!("Checkpoint-Computer -Description {} -RestorePointType MODIFY_SETTINGS -ErrorAction Stop", quote(description));
    let made = powershell::run(&script).map(|_| ()).map_err(|e| {
        if e.to_lowercase().contains("disabled") || e.to_lowercase().contains("system restore") {
            "System Protection is off for C:. Turn it on in Windows Settings > System > About > System protection, then try again.".to_string()
        } else {
            e
        }
    });
    // Always put it back, whether or not the point was made. A failure here is reported, but never hides a failure above.
    let back = pcopti_core::restore_frequency::put_back(&mut crate::winreg_impl::WinRegistry, &m);
    made?;
    back
}

/// Restarts Windows and rolls system settings back to the given point. Only called after the confirmation dialog.
pub fn restore(sequence: &str) -> Result<(), String> {
    let n: u32 = sequence.parse().map_err(|_| "Not a restore point number".to_string())?;
    powershell::run(&format!("Restore-Computer -RestorePoint {n} -Confirm:$false")).map(|_| ())
}
