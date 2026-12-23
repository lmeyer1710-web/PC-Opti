//! Whether Microsoft still supports this PC's version of Windows, for a read-only card.
//!
//! The dates are data in this file, each with its Microsoft source, the day it was checked and the day it stops being
//! trusted (`expires`). After that day the card says the dates are out of date instead of repeating them: Lathe never
//! shows an old support date as current. Nothing is fetched at run time and nothing is changed.
//! To refresh an entry, see `docs/refreshing-known-issues.md`.

use super::fact::{parse_time, FactFile, Facts, Time};
use serde::Serialize;

/// One product line Microsoft publishes a support end date for.
pub struct Entry {
    pub product: &'static str,
    /// Exact `sys.windows.build` major numbers this entry covers (the part before the dot).
    pub builds: &'static [u32],
    /// `EditionID` values this entry covers (the edition fact is not in REQUIRED, so a PC without it is not covered).
    pub editions: &'static [&'static str],
    /// "YYYY-MM-DD", the last day of support as Microsoft lists it.
    pub ends: &'static str,
    pub source_title: &'static str,
    pub source_url: &'static str,
    /// "YYYY-MM-DD": the day the date was read from the source.
    pub checked_on: &'static str,
    /// "YYYY-MM-DD": after this day the entry is not shown as current.
    pub expires: &'static str,
}

/// Windows 10 Home and Pro, version 22H2 (build 19045). Microsoft Lifecycle page, read 2026-12-22 (stored copy):
/// version 22H2 start 10/18/2022, end 10/15/2025 6:59:59 AM UTC; the page text says Windows 10 "will reach end of
/// support on October 14, 2025". Only 22H2 and only Home and Pro were read: older Windows 10 versions and the
/// Enterprise and Education editions have their own dates, which this list does not claim to know.
/// Extended Security Updates are not covered: the page read does not mention them.
pub const ENTRIES: &[Entry] = &[Entry {
    product: "Windows 10 Home and Pro, version 22H2",
    builds: &[19045],
    editions: &["Core", "Professional"],
    ends: "2025-10-14",
    source_title: "Microsoft Lifecycle: Windows 10 Home and Pro",
    source_url: "https://learn.microsoft.com/en-us/lifecycle/products/windows-10-home-and-pro",
    checked_on: "2026-12-22",
    expires: "2027-06-22",
}];

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SupportCard {
    /// "ended", "supported" or "unknown" (not covered by the list, or the list is out of date).
    pub state: &'static str,
    pub product: Option<&'static str>,
    pub ends: Option<&'static str>,
    pub text: String,
    pub source_title: Option<&'static str>,
    pub source_url: Option<&'static str>,
    pub checked_on: Option<&'static str>,
    pub expires: Option<&'static str>,
}

fn day(s: &str) -> Option<Time> {
    parse_time(&format!("{s}T00:00:00Z"))
}

/// The card for a PC, or `None` when there is nothing to say: Windows 11 (build 22000 or higher) is not covered yet,
/// and a build that was not read gives no card. A Windows 10 PC the list does not cover gets an "unknown" card
/// that says so, never a guess.
pub fn card(build: Option<&str>, edition: Option<&str>, now: Time) -> Option<SupportCard> {
    let major: u32 = build?.split('.').next()?.parse().ok()?;
    if major >= 22000 || major < 10240 {
        return None;
    }
    let unknown = |why: &str| SupportCard {
        state: "unknown",
        product: None,
        ends: None,
        text: format!("{why} Microsoft's lifecycle pages list the support dates for your version of Windows."),
        source_title: None,
        source_url: Some("https://learn.microsoft.com/en-us/lifecycle/products/windows-10-home-and-pro"),
        checked_on: None,
        expires: None,
    };
    let Some(e) = ENTRIES.iter().find(|e| e.builds.contains(&major) && edition.is_some_and(|x| e.editions.contains(&x))) else {
        return Some(unknown("Lathe does not have the support date for this version or edition of Windows 10."));
    };
    let (Some(ends), Some(expires)) = (day(e.ends), day(e.expires)) else { return Some(unknown("Lathe could not read its own support date.")) };
    if now > expires + 86_400 {
        return Some(SupportCard {
            text: format!("Lathe's support dates were last checked on {} and are out of date, so it does not show them. Check Microsoft's lifecycle page for the current date.", e.checked_on),
            ..card_of(e, "unknown", false)
        });
    }
    let (state, text) = if now > ends + 86_400 {
        (
            "ended",
            format!(
                "Microsoft's lifecycle page lists support for {} as ended on {}. Windows keeps working. Lathe has not checked whether any extended update program applies to this PC; Microsoft's lifecycle page says what is offered.",
                e.product, e.ends
            ),
        )
    } else {
        ("supported", format!("Microsoft's lifecycle page lists support for {} until {}.", e.product, e.ends))
    };
    Some(SupportCard { text, ..card_of(e, state, true) })
}

/// The card for a scan: the build and edition facts as the collector read them.
pub fn card_for_scan(file: &FactFile, now: Time) -> Option<SupportCard> {
    let f = Facts::new(file, now);
    card(f.text("sys.windows.build"), f.text("sys.windows.edition"), now)
}

fn card_of(e: &'static Entry, state: &'static str, with_date: bool) -> SupportCard {
    SupportCard {
        state,
        product: Some(e.product),
        ends: with_date.then_some(e.ends),
        text: String::new(),
        source_title: Some(e.source_title),
        source_url: Some(e.source_url),
        checked_on: Some(e.checked_on),
        expires: Some(e.expires),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(d: &str) -> Time {
        day(d).unwrap() + 3600
    }

    #[test]
    fn every_entry_has_a_source_a_date_and_an_expiry_after_the_check() {
        for e in ENTRIES {
            let (checked, expires, ends) = (day(e.checked_on).unwrap(), day(e.expires).unwrap(), day(e.ends).unwrap());
            assert!(expires > checked, "{} expires before it was checked", e.product);
            assert!(expires - checked <= 200 * 86_400, "{} is trusted for more than about six months", e.product);
            assert!(ends > 0 && !e.builds.is_empty() && !e.editions.is_empty());
            assert!(e.source_url.starts_with("https://learn.microsoft.com/") || e.source_url.starts_with("https://support.microsoft.com/"), "{}", e.product);
            assert!(!e.source_title.is_empty());
        }
    }

    #[test]
    fn windows_10_pro_after_the_end_date_says_ended_with_the_source_and_makes_no_extra_claims() {
        let c = card(Some("19045.5000"), Some("Professional"), at("2026-12-22")).unwrap();
        assert_eq!((c.state, c.ends, c.product), ("ended", Some("2025-10-14"), Some("Windows 10 Home and Pro, version 22H2")));
        assert!(c.source_url.unwrap().contains("learn.microsoft.com") && c.checked_on == Some("2026-12-22") && c.expires == Some("2027-06-22"));
        assert!(c.text.contains("Windows keeps working") && c.text.contains("has not checked"), "{}", c.text);
    }

    #[test]
    fn before_the_end_date_it_says_supported_until() {
        let c = card(Some("19045.1"), Some("Core"), at("2025-06-01")).unwrap();
        assert_eq!((c.state, c.ends), ("supported", Some("2025-10-14")));
    }

    #[test]
    fn an_entry_past_its_expiry_is_not_shown_as_current() {
        let c = card(Some("19045.1"), Some("Professional"), at("2027-06-24")).unwrap();
        assert_eq!((c.state, c.ends), ("unknown", None));
        assert!(c.text.contains("out of date") && c.text.contains("2026-12-22"));
    }

    #[test]
    fn what_the_list_does_not_cover_is_unknown_never_guessed_and_windows_11_gets_no_card() {
        assert_eq!(card(Some("19045.1"), Some("Enterprise"), at("2026-12-22")).unwrap().state, "unknown");
        assert_eq!(card(Some("19045.1"), None, at("2026-12-22")).unwrap().state, "unknown");
        assert_eq!(card(Some("19044.1"), Some("Professional"), at("2026-12-22")).unwrap().state, "unknown");
        assert_eq!(card(Some("26200.7309"), Some("Professional"), at("2026-12-22")), None);
        assert_eq!(card(None, Some("Professional"), at("2026-12-22")), None);
        assert_eq!(card(Some("garbage"), Some("Professional"), at("2026-12-22")), None);
    }
}
