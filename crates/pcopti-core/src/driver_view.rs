//! What graphics driver and BIOS are installed, and where the maker publishes newer ones. Lathe only reads the
//! installed versions and shows a link: it never downloads, installs or updates a driver or a BIOS, and it does not
//! claim that anything is out of date. Its wording is "check the maker's page".

use crate::parse;
use serde::{Deserialize, Serialize};

/// What the PC reports, as read by the Windows side.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Raw {
    pub gpus: Vec<RawGpu>,
    pub bios_vendor: String,
    pub bios_version: String,
    /// "YYYY-MM-DD" or empty.
    pub bios_date: String,
    pub board_maker: String,
    pub board_model: String,
}

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct RawGpu {
    pub name: String,
    pub maker: String,
    pub driver_version: String,
    /// "YYYY-MM-DD" or empty.
    pub driver_date: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Row {
    /// "Graphics driver" or "BIOS".
    pub what: String,
    pub name: String,
    pub installed: String,
    /// The date the installed one was released, when known.
    pub released: String,
    /// Days between that date and today, when both are known. A plain fact, not a verdict.
    pub age_days: Option<i64>,
    /// The maker's page, from a fixed list, or empty when the maker is not one Lathe knows.
    pub link: String,
    /// Always says to check the maker's page; never says the driver or BIOS is old.
    pub note: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DriverView {
    pub rows: Vec<Row>,
}

/// The words in a maker or product name, lower case, split at anything that is not a letter or a digit.
fn words(s: &str) -> Vec<String> {
    s.to_ascii_lowercase().split(|c: char| !c.is_ascii_alphanumeric()).filter(|w| !w.is_empty()).map(String::from).collect()
}

/// The maker's driver page, for a GPU maker Lathe knows. Fixed addresses only; whole words only.
pub fn gpu_page(maker_or_name: &str) -> Option<&'static str> {
    let w = words(maker_or_name);
    let has = |x: &str| w.iter().any(|y| y == x);
    if has("nvidia") || has("geforce") {
        Some("https://www.nvidia.com/en-us/drivers/")
    } else if has("amd") || has("radeon") || (has("advanced") && has("micro") && has("devices")) {
        Some("https://www.amd.com/en/support/download/drivers.html")
    } else if has("intel") {
        Some("https://www.intel.com/content/www/us/en/download-center/home.html")
    } else {
        None
    }
}

/// The support page of a motherboard or PC maker Lathe knows. A BIOS is the maker's, so it is the board maker's page.
pub fn board_page(maker: &str) -> Option<&'static str> {
    let w = words(maker);
    let has = |x: &str| w.iter().any(|y| y == x);
    if has("asustek") || has("asus") {
        Some("https://www.asus.com/support/")
    } else if has("msi") || (has("micro") && has("star")) {
        Some("https://www.msi.com/support")
    } else if has("gigabyte") {
        Some("https://www.gigabyte.com/Support")
    } else if has("asrock") {
        Some("https://www.asrock.com/support/")
    } else if has("dell") {
        Some("https://www.dell.com/support/home/")
    } else if has("hewlett") || has("hp") {
        Some("https://support.hp.com/")
    } else if has("lenovo") {
        Some("https://support.lenovo.com/")
    } else {
        None
    }
}

fn plain(s: &str) -> String {
    s.chars().filter(|c| !c.is_control()).collect::<String>().trim().chars().take(120).collect()
}

/// `today` is "YYYY-MM-DD".
pub fn build(raw: &Raw, today: &str) -> DriverView {
    let mut rows = Vec::new();
    for g in raw.gpus.iter().filter(|g| !g.name.trim().is_empty() && !g.driver_version.trim().is_empty()) {
        let is_nvidia = g.name.to_ascii_lowercase().contains("nvidia") || g.maker.to_ascii_lowercase().contains("nvidia");
        let page = gpu_page(&g.maker).or_else(|| gpu_page(&g.name));
        rows.push(Row {
            what: "Graphics driver".into(),
            name: plain(&g.name),
            installed: plain(&parse::gpu_driver_version(is_nvidia, g.driver_version.trim())),
            released: plain(&g.driver_date),
            age_days: parse::days_between(&g.driver_date, today).filter(|d| *d >= 0),
            link: page.unwrap_or("").into(),
            note: match page {
                Some(_) => "Check the maker's page for a newer driver. Lathe does not install drivers.".into(),
                None => "Check your graphics card maker's page for a newer driver. Lathe does not install drivers.".into(),
            },
        });
    }
    if !raw.bios_version.trim().is_empty() {
        let page = board_page(&raw.board_maker).or_else(|| board_page(&raw.bios_vendor));
        let board = [plain(&raw.board_maker), plain(&raw.board_model)].into_iter().filter(|s| !s.is_empty()).collect::<Vec<_>>().join(" ");
        rows.push(Row {
            what: "BIOS".into(),
            name: if board.is_empty() { plain(&raw.bios_vendor) } else { board },
            installed: plain(&raw.bios_version),
            released: plain(&raw.bios_date),
            age_days: parse::days_between(&raw.bios_date, today).filter(|d| *d >= 0),
            link: page.unwrap_or("").into(),
            note: "Check the maker's page for your exact board model. A BIOS update can brick a PC if it is interrupted, so Lathe never installs one.".into(),
        });
    }
    DriverView { rows }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn gpu(name: &str, maker: &str, ver: &str, date: &str) -> RawGpu {
        RawGpu { name: name.into(), maker: maker.into(), driver_version: ver.into(), driver_date: date.into() }
    }

    #[test]
    fn an_nvidia_driver_is_shown_as_on_the_box_with_the_nvidia_page() {
        let raw = Raw { gpus: vec![gpu("NVIDIA GeForce RTX 4070", "NVIDIA", "32.0.15.5993", "2026-12-10")], ..Raw::default() };
        let v = build(&raw, "2026-12-22");
        assert_eq!(v.rows.len(), 1);
        let r = &v.rows[0];
        assert_eq!((r.installed.as_str(), r.age_days), ("559.93", Some(12)));
        assert_eq!(r.link, "https://www.nvidia.com/en-us/drivers/");
        assert!(r.note.contains("Check the maker's page") && !r.note.to_lowercase().contains("outdated"));
    }

    #[test]
    fn amd_and_intel_get_their_own_pages_and_an_unknown_maker_gets_none() {
        let raw = Raw { gpus: vec![gpu("AMD Radeon RX 7800 XT", "Advanced Micro Devices, Inc.", "31.0.24033.1003", "2026-11-01"), gpu("Intel(R) Arc(TM) A770", "Intel Corporation", "32.0.101.5000", ""), gpu("Mystery GPU", "Contoso", "1.0", "")], ..Raw::default() };
        let v = build(&raw, "2026-12-22");
        assert!(v.rows[0].link.contains("amd.com"));
        assert!(v.rows[1].link.contains("intel.com"));
        assert_eq!(v.rows[2].link, "");
        assert_eq!(v.rows[2].age_days, None);
    }

    #[test]
    fn the_bios_row_links_to_the_board_makers_support_page_and_warns_about_flashing() {
        let raw = Raw { bios_vendor: "American Megatrends Inc.".into(), bios_version: "3205".into(), bios_date: "2026-03-04".into(), board_maker: "ASUSTeK COMPUTER INC.".into(), board_model: "ROG STRIX B650-A".into(), ..Raw::default() };
        let v = build(&raw, "2026-12-22");
        let r = &v.rows[0];
        assert_eq!((r.what.as_str(), r.name.as_str(), r.installed.as_str()), ("BIOS", "ASUSTeK COMPUTER INC. ROG STRIX B650-A", "3205"));
        assert_eq!(r.link, "https://www.asus.com/support/");
        assert!(r.note.contains("never installs"));
        assert_eq!(r.age_days, Some(293));
    }

    #[test]
    fn missing_or_future_dates_give_no_age_and_empty_reads_give_no_rows() {
        let raw = Raw { gpus: vec![gpu("NVIDIA X", "NVIDIA", "32.0.15.5000", "2027-01-01")], ..Raw::default() };
        assert_eq!(build(&raw, "2026-12-22").rows[0].age_days, None, "a date in the future is not an age");
        assert!(build(&Raw::default(), "2026-12-22").rows.is_empty());
        assert!(build(&Raw { gpus: vec![gpu("", "x", "1", "")], ..Raw::default() }, "2026-12-22").rows.is_empty());
    }

    #[test]
    fn text_from_the_pc_is_cleaned_and_the_json_is_camel_case() {
        let raw = Raw { gpus: vec![gpu("NVIDIA\u{7} RTX", "NVIDIA", "32.0.15.5993", "")], ..Raw::default() };
        let v = build(&raw, "2026-12-22");
        assert_eq!(v.rows[0].name, "NVIDIA RTX");
        let j = serde_json::to_value(&v).unwrap();
        assert!(j["rows"][0].get("ageDays").is_some());
    }

    #[test]
    fn makers_match_on_whole_words_only() {
        assert_eq!(gpu_page("Samsung Display"), None, "no 'amd' hidden in a longer word");
        assert_eq!(gpu_page("Intelligent Graphics Co"), None);
        assert_eq!(board_page("Comsmsiko Ltd"), None);
        assert_eq!(board_page("Shipping Ltd"), None, "'hp' inside another word");
        assert!(board_page("Micro-Star International Co., Ltd.").is_some());
        assert!(gpu_page("Radeon RX 7800 XT").is_some());
    }

    #[test]
    fn no_link_is_ever_built_from_pc_text() {
        for r in build(&Raw { gpus: vec![gpu("x", "http://evil.example", "1", "")], bios_version: "1".into(), board_maker: "javascript:alert(1)".into(), ..Raw::default() }, "2026-12-22").rows {
            assert_eq!(r.link, "");
        }
    }
}
