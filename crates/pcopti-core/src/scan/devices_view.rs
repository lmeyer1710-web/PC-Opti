//! The parts of this PC by model name, from the collector's `device.inventory` fact: graphics, monitors, audio,
//! USB controllers, drives and network adapters. Names only. The collector never asks for serial numbers, MAC
//! addresses or IP addresses, and this view drops any name word that looks like one anyway (a long mix of letters
//! and digits, a MAC, an IPv4 address), so one that slipped into a driver's name still never reaches the screen.

use super::fact::Facts;
use serde::Serialize;

/// The groups, in the order the screen shows them: (key in the fact, label).
const GROUPS: [(&str, &str); 6] = [
    ("gpu", "Graphics"),
    ("monitors", "Monitors"),
    ("audio", "Audio"),
    ("usb_controllers", "USB controllers"),
    ("drives", "Drives"),
    ("network", "Network adapters"),
];

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DeviceGroup {
    pub key: &'static str,
    pub label: &'static str,
    /// False when this list could not be read; then `names` is empty and that means "not checked", not "none".
    pub checked: bool,
    pub names: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DeviceInventory {
    /// False when the whole inventory was not read.
    pub checked: bool,
    pub groups: Vec<DeviceGroup>,
}

/// A word that looks like a serial number, MAC or address: 12 or more letters and digits with both kinds, a
/// MAC-like run of hex pairs, or dotted numbers.
fn looks_private(word: &str) -> bool {
    let alnum = word.chars().filter(|c| c.is_ascii_alphanumeric()).count();
    let has_digit = word.chars().any(|c| c.is_ascii_digit());
    let has_alpha = word.chars().any(|c| c.is_ascii_alphabetic());
    if alnum >= 12 && has_digit && has_alpha {
        return true;
    }
    let parts: Vec<&str> = word.split([':', '-']).collect();
    if parts.len() >= 6 && parts.iter().all(|p| p.len() == 2 && p.chars().all(|c| c.is_ascii_hexdigit())) {
        return true;
    }
    word.split('.').count() == 4 && word.split('.').all(|p| !p.is_empty() && p.chars().all(|c| c.is_ascii_digit()))
}

fn clean(name: &str) -> Option<String> {
    let kept: Vec<&str> = name.split_whitespace().filter(|w| !looks_private(w)).collect();
    let text = kept.join(" ");
    if text.is_empty() { None } else { Some(text) }
}

pub fn device_inventory(facts: &Facts) -> DeviceInventory {
    let Some(v) = facts.value("device.inventory") else { return DeviceInventory { checked: false, groups: vec![] } };
    let groups = GROUPS
        .iter()
        .map(|(key, label)| match v.get(*key).and_then(|x| x.as_array()) {
            Some(list) => {
                let mut names: Vec<String> = list.iter().filter_map(|n| n.as_str()).filter_map(clean).collect();
                names.dedup();
                DeviceGroup { key, label, checked: true, names }
            }
            None => DeviceGroup { key, label, checked: false, names: vec![] },
        })
        .collect();
    DeviceInventory { checked: true, groups }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::{parse_time, FactFile};
    use serde_json::json;

    fn inv(fact: serde_json::Value) -> DeviceInventory {
        let mut fact = fact;
        fact["readAt"] = json!("2026-12-22T12:00:00Z");
        let file: FactFile = serde_json::from_value(json!({"format":"pcopti.facts","version":1,"facts":[fact]})).unwrap();
        device_inventory(&Facts::new(&file, parse_time("2026-12-22T12:00:00Z").unwrap()))
    }

    #[test]
    fn model_names_are_listed_in_order_and_a_list_that_failed_is_not_checked() {
        let i = inv(json!({"id":"device.inventory","state":"ok","value":{
            "gpu":["NVIDIA GeForce RTX 4070 SUPER"], "monitors":[], "audio":["Realtek High Definition Audio"],
            "usb_controllers":null, "drives":["Samsung SSD 980 PRO 1TB"], "network":["Intel(R) Wi-Fi 6E AX211 160MHz"]}}));
        assert!(i.checked);
        assert_eq!(i.groups.iter().map(|g| g.label).collect::<Vec<_>>(), ["Graphics", "Monitors", "Audio", "USB controllers", "Drives", "Network adapters"]);
        assert_eq!(i.groups[0].names, ["NVIDIA GeForce RTX 4070 SUPER"]);
        assert!(i.groups[1].checked && i.groups[1].names.is_empty(), "read, and there are none");
        assert!(!i.groups[3].checked && i.groups[3].names.is_empty(), "failed read is not 'none'");
    }

    #[test]
    fn serial_mac_and_address_looking_words_never_come_through() {
        let i = inv(json!({"id":"device.inventory","state":"ok","value":{
            "gpu":[], "monitors":[], "audio":[], "usb_controllers":[],
            "drives":["Samsung SSD 980 PRO S6B0NG0R123456X", "WD_BLACK SN850X 2000GB"],
            "network":["Adapter 00:1A:2B:3C:4D:5E", "Adapter 192.168.1.20", "ONLYASERIAL1234567"]}}));
        assert_eq!(i.groups[4].names, ["Samsung SSD 980 PRO", "WD_BLACK SN850X 2000GB"]);
        assert_eq!(i.groups[5].names, ["Adapter"], "both cleaned to the same name, listed once");
    }

    #[test]
    fn a_denied_inventory_is_not_checked() {
        let i = inv(json!({"id":"device.inventory","state":"denied","value":null}));
        assert!(!i.checked && i.groups.is_empty());
    }
}
