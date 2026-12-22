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
    /// For "Key=Value;Key2=Value2;" strings: set only this one pair and keep the rest.
    pub kv: bool,
}

impl RegOp {
    /// The value this op wants, given what is there now. For a key=value op that is the
    /// current string with one pair changed; for anything else it is the fixed value.
    pub fn desired(&self, current: Option<&RegValue>) -> RegValue {
        match (&self.value, self.kv) {
            (RegValue::Str(pair), true) => {
                let cur = match current { Some(RegValue::Str(s)) => s.as_str(), _ => "" };
                let (k, v) = pair.split_once('=').unwrap_or((pair.as_str(), ""));
                RegValue::Str(set_kv(cur, k, v))
            }
            _ => self.value.clone(),
        }
    }

    /// "HKLM\SYSTEM\...\Name", the text the UI shows.
    pub fn target(&self) -> String {
        format!("{}\\{}\\{}", self.hive, self.path, self.name)
    }
}

pub struct TweakDef {
    pub id: &'static str,
    pub ops: Vec<RegOp>,
}

/// The value of `key` inside "A=1;B=2;" text, if the pair is there.
pub fn get_kv(current: &str, key: &str) -> Option<String> {
    current.split(';').map(str::trim).filter(|p| !p.is_empty()).find_map(|p| {
        let (k, v) = p.split_once('=').unwrap_or((p, ""));
        k.eq_ignore_ascii_case(key).then(|| v.to_string())
    })
}

/// Sets `key` to `value` inside "A=1;B=2;" text, keeping every other pair and their order.
pub fn set_kv(current: &str, key: &str, value: &str) -> String {
    let mut found = false;
    let mut out = String::new();
    for part in current.split(';').map(str::trim).filter(|p| !p.is_empty()) {
        let k = part.split_once('=').map_or(part, |(k, _)| k);
        if k.eq_ignore_ascii_case(key) {
            found = true;
            out.push_str(&format!("{key}={value};"));
        } else {
            out.push_str(part);
            out.push(';');
        }
    }
    if !found {
        out.push_str(&format!("{key}={value};"));
    }
    out
}

fn dword(hive: Hive, path: &'static str, name: &'static str, v: u32) -> RegOp {
    RegOp { hive, path, name, value: RegValue::Dword(v), kv: false }
}
fn string(hive: Hive, path: &'static str, name: &'static str, v: &str) -> RegOp {
    RegOp { hive, path, name, value: RegValue::Str(v.to_string()), kv: false }
}
fn kv(hive: Hive, path: &'static str, name: &'static str, pair: &str) -> RegOp {
    RegOp { hive, path, name, value: RegValue::Str(pair.to_string()), kv: true }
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
        // Game Mode: Windows prioritises the game and pauses Windows Update installs while playing.
        // AMD's 3D V-Cache driver also relies on it to keep games on the cache die of dual-die X3D chips.
        TweakDef {
            id: "game-mode",
            ops: vec![dword(Hkcu, r"Software\Microsoft\GameBar", "AutoGameModeEnabled", 1), dword(Hkcu, r"Software\Microsoft\GameBar", "AllowAutoGameMode", 1)],
        },
        // Optimizations for windowed games: DX10/11 games in (borderless) windows use the flip model,
        // which Microsoft documents as lower latency. Only this one pair changes in the string.
        TweakDef { id: "windowed-opt", ops: vec![kv(Hkcu, r"Software\Microsoft\DirectX\UserGpuPreferences", "DirectXUserGlobalSettings", "SwapEffectUpgradeEnable=1")] },
        // Multiplane overlay off: NVIDIA's own fix for flicker and stutter on some driver and monitor
        // combinations. Not recommended unless you see those symptoms; needs a restart.
        TweakDef { id: "mpo-off", ops: vec![dword(Hklm, r"SOFTWARE\Microsoft\Windows\Dwm", "OverlayTestMode", 5)] },
        TweakDef { id: "transparency", ops: vec![dword(Hkcu, r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "EnableTransparency", 0)] },
    ]
}

/// Repairs the scan can make by itself: each puts one wrong setting back to the Windows default. They are not
/// optimisations, so they are not in `tweak_defs` (which feeds the Optimizations screen), but they go through
/// the same journal, so each one is logged and can be undone.
pub fn repair_defs() -> Vec<TweakDef> {
    use Hive::*;
    let svc = |id: &'static str, path: &'static str| TweakDef { id, ops: vec![dword(Hklm, path, "Start", 2)] };
    vec![
        // Crash dumps back to Windows' default: automatic memory dump.
        TweakDef { id: "fix.crash-dump", ops: vec![dword(Hklm, r"SYSTEM\CurrentControlSet\Control\CrashControl", "CrashDumpEnabled", 7)] },
        // Start type back to Automatic. Only the Start value changes; trigger settings are left alone.
        svc("fix.svc-dhcp", r"SYSTEM\CurrentControlSet\Services\Dhcp"),
        svc("fix.svc-dnscache", r"SYSTEM\CurrentControlSet\Services\Dnscache"),
        svc("fix.svc-eventlog", r"SYSTEM\CurrentControlSet\Services\EventLog"),
    ]
}

/// The value Windows itself uses when nobody has set this one, where that is a documented fixed value. Most of
/// these settings have no such value (Windows decides by hardware), and for those this is `None` and Lathe offers
/// no reset.
pub fn known_default(tweak_id: &str, op: &RegOp) -> Option<RegValue> {
    match (tweak_id, op.name) {
        ("transparency", "EnableTransparency") => Some(RegValue::Dword(1)),
        ("dvr", "GameDVR_Enabled") | ("dvr", "AppCaptureEnabled") => Some(RegValue::Dword(1)),
        _ => None,
    }
}

pub fn find(id: &str) -> Option<TweakDef> {
    tweak_defs().into_iter().chain(repair_defs()).find(|t| t.id == id)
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
        let cur = reg.get(op.hive, op.path, op.name)?;
        if cur.as_ref() != Some(&op.desired(cur.as_ref())) {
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
            let cur = reg.get(op.hive, op.path, op.name)?;
            Ok(ChangePreview { kind: "registry", target: op.target(), to: op.desired(cur.as_ref()).to_string(), from: show(&cur) })
        })
        .collect()
}
