use crate::registry::{show, Hive, RegValue, Registry};
use serde::Serialize;

const MMCSS: &str = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile";
const MMCSS_GAMES: &str = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games";

/// One registry value a tweak sets.
#[derive(Clone, Debug)]
pub struct RegOp {
    pub hive: Hive,
    pub path: &'static str,
    pub name: &'static str,
    pub value: RegValue,
}

impl RegOp {
    /// "HKLM\SYSTEM\...\Name", the text the UI shows.
    pub fn target(&self) -> String {
        format!("{}\\{}\\{}", self.hive, self.path, self.name)
    }
}

pub struct TweakDef {
    pub id: &'static str,
    pub ops: Vec<RegOp>,
}

fn dword(hive: Hive, path: &'static str, name: &'static str, v: u32) -> RegOp {
    RegOp { hive, path, name, value: RegValue::Dword(v) }
}
fn string(hive: Hive, path: &'static str, name: &'static str, v: &str) -> RegOp {
    RegOp { hive, path, name, value: RegValue::Str(v.to_string()) }
}

/// Every tweak that is only registry values. Anything else (services, power plans,
/// NVIDIA settings, DNS) is not here and stays unavailable until it has its own code.
pub fn tweak_defs() -> Vec<TweakDef> {
    use Hive::*;
    vec![
        TweakDef { id: "power-throttling", ops: vec![dword(Hklm, r"SYSTEM\CurrentControlSet\Control\Power\PowerThrottling", "PowerThrottlingOff", 1)] },
        TweakDef { id: "hags", ops: vec![dword(Hklm, r"SYSTEM\CurrentControlSet\Control\GraphicsDrivers", "HwSchMode", 2)] },
        TweakDef {
            id: "mmcss",
            ops: vec![
                dword(Hklm, MMCSS, "SystemResponsiveness", 10),
                dword(Hklm, MMCSS_GAMES, "GPU Priority", 8),
                dword(Hklm, MMCSS_GAMES, "Priority", 6),
                string(Hklm, MMCSS_GAMES, "Scheduling Category", "High"),
            ],
        },
        TweakDef { id: "timer-res", ops: vec![dword(Hklm, r"SYSTEM\CurrentControlSet\Control\Session Manager\kernel", "GlobalTimerResolutionRequests", 1)] },
        TweakDef { id: "net-throttle", ops: vec![dword(Hklm, MMCSS, "NetworkThrottlingIndex", 0xFFFF_FFFF)] },
        TweakDef {
            id: "dvr",
            ops: vec![
                dword(Hkcu, r"System\GameConfigStore", "GameDVR_Enabled", 0),
                dword(Hkcu, r"Software\Microsoft\Windows\CurrentVersion\GameDVR", "AppCaptureEnabled", 0),
            ],
        },
        TweakDef { id: "visual-perf", ops: vec![dword(Hkcu, r"Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects", "VisualFXSetting", 2)] },
        TweakDef { id: "transparency", ops: vec![dword(Hkcu, r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "EnableTransparency", 0)] },
    ]
}

pub fn find(id: &str) -> Option<TweakDef> {
    tweak_defs().into_iter().find(|t| t.id == id)
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "kebab-case")]
pub enum TweakStatus {
    Applied,
    NotApplied,
}

/// A tweak is applied only when every value it sets already holds its target.
pub fn status(reg: &dyn Registry, def: &TweakDef) -> Result<TweakStatus, String> {
    for op in &def.ops {
        if reg.get(op.hive, op.path, op.name)?.as_ref() != Some(&op.value) {
            return Ok(TweakStatus::NotApplied);
        }
    }
    Ok(TweakStatus::Applied)
}

/// The exact changes the dialog lists: where, what it is now, what it becomes.
#[derive(Clone, Debug, Serialize)]
pub struct ChangePreview {
    pub kind: &'static str,
    pub target: String,
    pub from: String,
    pub to: String,
}

pub fn preview(reg: &dyn Registry, def: &TweakDef) -> Result<Vec<ChangePreview>, String> {
    def.ops
        .iter()
        .map(|op| {
            Ok(ChangePreview {
                kind: "registry",
                target: op.target(),
                from: show(&reg.get(op.hive, op.path, op.name)?),
                to: op.value.to_string(),
            })
        })
        .collect()
}
