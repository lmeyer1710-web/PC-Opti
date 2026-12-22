//! Other programs that control the same hardware or files as Lathe: fan and lighting suites, tuning tools,
//! monitors, mod managers. Lathe only reads the list of running programs and says so; it never closes or changes
//! another program. Matching is by the exact exe file name (ignoring case), so a look-alike name does not match.

use serde::Serialize;
use std::collections::HashSet;

/// What Lathe is about to do, which decides which running programs matter.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    Fans,
    GameFiles,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "kebab-case")]
pub enum Role {
    /// Sets fan speeds.
    Fans,
    /// Sets lighting.
    Lights,
    /// Overclocking or tuning (can also set fans).
    Tuning,
    /// Reads sensors only. Two readers usually coexist; a driver they share can still clash.
    Monitor,
    /// Changes the files in a game folder or presents a virtual folder to the game.
    ModManager,
}

struct Known {
    exe: &'static str,
    name: &'static str,
    role: Role,
}

/// A short list of well-known programs. More can be added; a name that is not here is simply not reported.
const KNOWN: [Known; 17] = [
    Known { exe: "fancontrol.exe", name: "Fan Control", role: Role::Fans },
    Known { exe: "argusmonitor.exe", name: "Argus Monitor", role: Role::Fans },
    Known { exe: "speedfan.exe", name: "SpeedFan", role: Role::Fans },
    Known { exe: "msiafterburner.exe", name: "MSI Afterburner", role: Role::Tuning },
    Known { exe: "precisionx_x64.exe", name: "EVGA Precision X1", role: Role::Tuning },
    Known { exe: "icue.exe", name: "Corsair iCUE", role: Role::Lights },
    Known { exe: "openrgb.exe", name: "OpenRGB", role: Role::Lights },
    Known { exe: "lghub.exe", name: "Logitech G HUB", role: Role::Lights },
    Known { exe: "nzxt cam.exe", name: "NZXT CAM", role: Role::Fans },
    Known { exe: "armourycrate.usersessionhelper.exe", name: "ASUS Armoury Crate", role: Role::Fans },
    Known { exe: "msi center.exe", name: "MSI Center", role: Role::Fans },
    Known { exe: "hwinfo64.exe", name: "HWiNFO", role: Role::Monitor },
    Known { exe: "hwinfo32.exe", name: "HWiNFO", role: Role::Monitor },
    Known { exe: "librehardwaremonitor.exe", name: "LibreHardwareMonitor", role: Role::Monitor },
    Known { exe: "openhardwaremonitor.exe", name: "Open Hardware Monitor", role: Role::Monitor },
    Known { exe: "vortex.exe", name: "Vortex", role: Role::ModManager },
    Known { exe: "modorganizer.exe", name: "Mod Organizer 2", role: Role::ModManager },
];

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RunningTool {
    pub name: &'static str,
    pub role: Role,
}

/// Which known programs are running. `running_exes` are lower-case exe file names.
pub fn running_tools(running_exes: &HashSet<String>) -> Vec<RunningTool> {
    let mut out: Vec<RunningTool> = Vec::new();
    for k in &KNOWN {
        if running_exes.contains(k.exe) && !out.iter().any(|t| t.name == k.name) {
            out.push(RunningTool { name: k.name, role: k.role });
        }
    }
    out
}

/// The warning to show before `action`, or `None` when nothing relevant is running.
/// Fans: another program that sets fan speeds, lights or tuning can fight over them. Game files: a mod manager.
pub fn warning(action: Action, running_exes: &HashSet<String>) -> Option<String> {
    let relevant: Vec<RunningTool> = running_tools(running_exes)
        .into_iter()
        .filter(|t| match action {
            Action::Fans => matches!(t.role, Role::Fans | Role::Tuning | Role::Lights),
            Action::GameFiles => t.role == Role::ModManager,
        })
        .collect();
    if relevant.is_empty() {
        return None;
    }
    let names: Vec<&str> = relevant.iter().map(|t| t.name).collect();
    let list = match names.as_slice() {
        [one] => one.to_string(),
        [a, b] => format!("{a} and {b}"),
        many => format!("{} and {}", many[..many.len() - 1].join(", "), many[many.len() - 1]),
    };
    Some(match action {
        Action::Fans => format!("{list} {} running and may also control fans or lights. Two programs setting the same fans can fight each other. Lathe leaves them running; close one if the fans misbehave.", if relevant.len() == 1 { "is" } else { "are" }),
        Action::GameFiles => format!("{list} {} running. Close it before Lathe changes files in a game folder, so the two do not disagree about what is installed. Lathe never touches mod folders.", if relevant.len() == 1 { "is" } else { "are" }),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run(names: &[&str]) -> HashSet<String> {
        names.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn running_programs_are_found_by_exact_exe_name() {
        let t = running_tools(&run(&["fancontrol.exe", "game.exe", "hwinfo64.exe", "hwinfo32.exe"]));
        assert_eq!(t.iter().map(|x| x.name).collect::<Vec<_>>(), ["Fan Control", "HWiNFO"], "one HWiNFO even if two exes run");
        assert!(running_tools(&run(&["fancontrol2.exe", "notvortex.exe", "msiafterburner"])).is_empty());
        assert!(running_tools(&run(&[])).is_empty());
    }

    #[test]
    fn a_fan_warning_names_fan_light_and_tuning_programs_but_not_monitors() {
        let w = warning(Action::Fans, &run(&["msiafterburner.exe", "icue.exe", "hwinfo64.exe"])).unwrap();
        assert!(w.contains("MSI Afterburner and Corsair iCUE are running"), "{w}");
        assert!(!w.contains("HWiNFO"));
        assert!(warning(Action::Fans, &run(&["hwinfo64.exe", "vortex.exe"])).is_none(), "a monitor or a mod manager does not fight over fans");
    }

    #[test]
    fn a_game_file_warning_is_only_about_mod_managers() {
        let w = warning(Action::GameFiles, &run(&["vortex.exe", "fancontrol.exe"])).unwrap();
        assert!(w.starts_with("Vortex is running"), "{w}");
        assert!(w.contains("never touches mod folders"));
        assert!(warning(Action::GameFiles, &run(&["fancontrol.exe"])).is_none());
        let both = warning(Action::GameFiles, &run(&["vortex.exe", "modorganizer.exe"])).unwrap();
        assert!(both.starts_with("Vortex and Mod Organizer 2 are running"), "{both}");
    }

    #[test]
    fn three_names_read_as_a_list() {
        let w = warning(Action::Fans, &run(&["fancontrol.exe", "icue.exe", "msiafterburner.exe"])).unwrap();
        assert!(w.starts_with("Fan Control, MSI Afterburner and Corsair iCUE are running"), "{w}");
    }

    #[test]
    fn the_json_for_the_screen_is_camel_case() {
        let j = serde_json::to_value(running_tools(&run(&["vortex.exe"]))).unwrap();
        assert_eq!(j[0]["name"], "Vortex");
        assert_eq!(j[0]["role"], "mod-manager");
    }
}
