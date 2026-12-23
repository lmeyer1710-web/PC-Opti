//! The Windows power plans on this PC and the active one, read with `powercfg` (nothing is changed).
//! The text `powercfg` prints is translated on a non-English Windows, so only the GUIDs, the `*` mark and the
//! hexadecimal numbers are relied on, never the English words.

use serde::Serialize;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Plan {
    pub guid: String,
    pub name: String,
    pub active: bool,
}

/// A setting's value on mains power and on battery, as a whole number (a percentage for the processor states).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
pub struct Pair {
    pub ac: u32,
    pub dc: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PowerPlanView {
    pub plans: Vec<Plan>,
    pub active: Option<Plan>,
    /// Lowest and highest processor state of the active plan, when they could be read.
    pub processor_min: Option<Pair>,
    pub processor_max: Option<Pair>,
}

fn is_guid(s: &str) -> bool {
    let p: Vec<&str> = s.split('-').collect();
    p.len() == 5
        && [8, 4, 4, 4, 12].iter().zip(&p).all(|(n, x)| x.len() == *n && x.chars().all(|c| c.is_ascii_hexdigit()))
}

/// One line of `powercfg /list`: `Power Scheme GUID: <guid>  (<name>) [*]`.
fn plan_line(line: &str) -> Option<Plan> {
    let guid = line.split(|c: char| c.is_whitespace() || c == ':').find(|w| is_guid(w))?.to_ascii_lowercase();
    let open = line.find('(')?;
    let close = line.rfind(')')?;
    if close <= open {
        return None;
    }
    let name = line[open + 1..close].trim();
    if name.is_empty() || name.chars().count() > 80 || name.chars().any(|c| c.is_control()) {
        return None;
    }
    Some(Plan { guid, name: name.to_string(), active: line.trim_end().ends_with('*') })
}

pub fn parse_list(out: &str) -> Vec<Plan> {
    let mut plans: Vec<Plan> = Vec::new();
    for p in out.lines().filter_map(plan_line) {
        if !plans.iter().any(|q| q.guid == p.guid) {
            plans.push(p);
        }
    }
    plans
}

/// The active plan's GUID from `powercfg /getactivescheme`.
pub fn parse_active_guid(out: &str) -> Option<String> {
    out.split(|c: char| c.is_whitespace() || c == ':').find(|w| is_guid(w)).map(|g| g.to_ascii_lowercase())
}

/// The two `0x...` numbers at the end of a `powercfg /query` for one setting: mains first, then battery.
pub fn parse_pair(out: &str) -> Option<Pair> {
    let hex: Vec<u32> = out
        .lines()
        .filter_map(|l| {
            let w = l.split_whitespace().last()?;
            u32::from_str_radix(w.strip_prefix("0x")?, 16).ok()
        })
        .collect();
    let [.., ac, dc] = hex[..] else { return None };
    if ac > 100 || dc > 100 {
        return None;
    }
    Some(Pair { ac, dc })
}

pub fn build(list: &str, active_guid: Option<&str>, min: Option<&str>, max: Option<&str>) -> PowerPlanView {
    let mut plans = parse_list(list);
    let guid = active_guid.map(str::to_ascii_lowercase);
    if let Some(g) = &guid {
        for p in &mut plans {
            p.active = &p.guid == g;
        }
    }
    let active = plans.iter().find(|p| p.active).cloned();
    let have_active = active.is_some();
    PowerPlanView {
        plans,
        active,
        processor_min: min.and_then(parse_pair).filter(|_| have_active),
        processor_max: max.and_then(parse_pair).filter(|_| have_active),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const LIST: &str = "Existing Power Schemes (* Active)\n-----------------------------------\n\
Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced) *\n\
Power Scheme GUID: 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c  (High performance)\n\
Power Scheme GUID: a1841308-3541-4fab-bc81-f71556f20b4a  (Power saver)\n";

    #[test]
    fn the_plans_and_the_marked_one_are_read() {
        let p = parse_list(LIST);
        assert_eq!(p.len(), 3);
        assert_eq!((p[0].name.as_str(), p[0].active), ("Balanced", true));
        assert!(!p[1].active && !p[2].active);
    }

    #[test]
    fn a_translated_listing_still_works() {
        let p = parse_list("Schéma GUID : 381b4222-f694-41f0-9685-ff5bb260df2e  (Utilisation normale) *\n");
        assert_eq!(p.len(), 1);
        assert_eq!(p[0].name, "Utilisation normale");
        assert!(p[0].active);
    }

    #[test]
    fn junk_lines_and_bad_guids_are_skipped() {
        assert!(parse_list("Power Scheme GUID: not-a-guid  (X)\nnothing here\n").is_empty());
        assert!(parse_list("Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  ()\n").is_empty());
    }

    #[test]
    fn the_active_guid_comes_from_getactivescheme() {
        assert_eq!(parse_active_guid("Power Scheme GUID: 8C5E7FDA-E8BF-4A96-9A85-A6E23A8C635C  (High performance)").as_deref(), Some("8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c"));
        assert_eq!(parse_active_guid("access denied"), None);
    }

    #[test]
    fn a_query_gives_mains_then_battery() {
        let q = "  Power Setting GUID: 893dee8e-2bef-41e0-89c6-b55d0929964c  (Minimum processor state)\n\
    Minimum Possible Setting: 0x00000000\n    Maximum Possible Setting: 0x00000064\n    Possible Settings increment: 0x00000001\n\
    Current AC Power Setting Index: 0x00000005\n    Current DC Power Setting Index: 0x0000000a\n";
        // the two possible-setting lines come before; only the last two count
        assert_eq!(parse_pair(q), Some(Pair { ac: 5, dc: 10 }));
        assert_eq!(parse_pair("Current AC Power Setting Index: 0x00000005\n"), None);
        assert_eq!(parse_pair("a: 0x000000ff\nb: 0x00000001\n"), None, "over 100 is not a percentage");
    }

    #[test]
    fn the_view_marks_the_active_plan_by_guid_and_drops_settings_without_one() {
        let v = build(LIST, Some("8C5E7FDA-E8BF-4A96-9A85-A6E23A8C635C"), Some("x: 0x00000064\ny: 0x00000064\n"), None);
        assert_eq!(v.active.as_ref().unwrap().name, "High performance");
        assert_eq!(v.plans.iter().filter(|p| p.active).count(), 1);
        assert_eq!(v.processor_min, Some(Pair { ac: 100, dc: 100 }));
        assert_eq!(v.processor_max, None);
        let none = build("nothing", None, Some("x: 0x00000064\ny: 0x00000064\n"), None);
        assert!(none.plans.is_empty() && none.active.is_none() && none.processor_min.is_none());
    }

    #[test]
    fn the_json_is_camel_case() {
        let v = build(LIST, None, None, None);
        let j = serde_json::to_value(&v).unwrap();
        assert!(j.get("processorMin").is_some() && j["plans"][0].get("guid").is_some());
    }
}
