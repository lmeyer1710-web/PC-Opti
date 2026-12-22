//! Windows' per-app graphics preference on PCs with two graphics cards (a laptop's integrated and
//! dedicated chip). Read-only. It says which scanned games have no preference entry at all, and
//! nothing else: what a set value means is not worded until it is confirmed on a real PC, and no
//! speed is promised. A missing entry is the normal state for most games, so it is reported as
//! "notSet", never as a warning. A PC with one real graphics card gets no warning.

use serde::Serialize;

/// Registry key under HKEY_CURRENT_USER. Each value is named by a program's full path.
pub const KEY: &str = r"SOFTWARE\Microsoft\DirectX\UserGpuPreferences";

/// Adapters that are not graphics cards: Windows' fallback and remote-session drivers.
fn is_real_gpu(name: &str) -> bool {
    let n = name.to_lowercase();
    !n.trim().is_empty() && !["microsoft basic", "microsoft remote", "remote display", "virtual", "parsec", "indirect display"].iter().any(|w| n.contains(w))
}

/// The graphics cards in the list, with fallback and virtual adapters left out.
pub fn real_gpus(names: &[String]) -> Vec<String> {
    names.iter().filter(|n| is_real_gpu(n)).cloned().collect()
}

/// What the registry says for one game's program.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Entry {
    /// The value is not there.
    Missing,
    /// The value is there; the text is exactly what the registry holds ("GpuPreference=2;").
    Set(String),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GameGpuPref {
    pub game_id: String,
    pub name: String,
    /// "set" (an entry exists), "notSet" (no entry on a two-card PC; the normal state for most games, so it is
    /// information, not a warning), "ok" (one card, nothing to choose) or "notMeasured".
    pub state: &'static str,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GpuPrefReport {
    pub gpus: Vec<String>,
    pub two_cards: bool,
    pub games: Vec<GameGpuPref>,
    pub note: &'static str,
}

pub const NOTE: &str = "Windows decides which graphics card runs a game unless a preference is set (Settings > System > Display > Graphics). Lathe only reads this and changes nothing. It does not say which card is better for a game.";

/// `games` are (id, name, entry); an entry of None means the program could not be found to check.
pub fn check(gpu_names: &[String], games: &[(String, String, Option<Entry>)]) -> GpuPrefReport {
    let gpus = real_gpus(gpu_names);
    let two_cards = gpus.len() >= 2;
    let rows = games
        .iter()
        .map(|(id, name, e)| {
            let (state, text) = match e {
                None => ("notMeasured", "Lathe could not find this game's program to check.".to_string()),
                Some(_) if !two_cards => ("ok", "This PC has one graphics card, so there is nothing to choose.".to_string()),
                Some(Entry::Set(_)) => ("set", "A graphics preference is set for this game in Windows.".to_string()),
                Some(Entry::Missing) => ("notSet", "No graphics preference is set for this game, so Windows picks the card.".to_string()),
            };
            GameGpuPref { game_id: id.clone(), name: name.clone(), state, text }
        })
        .collect();
    GpuPrefReport { gpus, two_cards, games: rows, note: NOTE }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn names(v: &[&str]) -> Vec<String> {
        v.iter().map(|s| s.to_string()).collect()
    }
    fn game(id: &str, e: Option<Entry>) -> (String, String, Option<Entry>) {
        (id.into(), id.into(), e)
    }

    #[test]
    fn fallback_and_virtual_adapters_do_not_make_a_second_card() {
        let one = real_gpus(&names(&["NVIDIA GeForce RTX 4070", "Microsoft Basic Display Adapter", "Microsoft Remote Display Adapter", "Parsec Virtual Display Adapter"]));
        assert_eq!(one, ["NVIDIA GeForce RTX 4070"]);
        assert!(real_gpus(&names(&["", "  "])).is_empty());
    }

    #[test]
    fn only_a_two_card_pc_with_no_entry_reports_not_set() {
        let two = names(&["Intel(R) UHD Graphics", "NVIDIA GeForce RTX 4060 Laptop GPU"]);
        let r = check(&two, &[game("a", Some(Entry::Missing)), game("b", Some(Entry::Set("GpuPreference=2;".into()))), game("c", None)]);
        assert!(r.two_cards);
        let st: Vec<_> = r.games.iter().map(|g| g.state).collect();
        assert_eq!(st, ["notSet", "set", "notMeasured"]);
        let one = check(&names(&["NVIDIA GeForce RTX 4070"]), &[game("a", Some(Entry::Missing))]);
        assert!(!one.two_cards);
        assert_eq!(one.games[0].state, "ok", "a one-card PC gets no warning");
        let none = check(&[], &[game("a", Some(Entry::Missing))]);
        assert_eq!(none.games[0].state, "ok");
        assert!(!r.games.iter().any(|g| g.state == "needsAttention"), "never a warning state");
    }

    #[test]
    fn the_wording_makes_no_claim_about_what_a_value_means_or_about_speed() {
        let two = names(&["Intel(R) UHD Graphics", "NVIDIA GeForce RTX 4060 Laptop GPU"]);
        let r = check(&two, &[game("a", Some(Entry::Missing)), game("b", Some(Entry::Set("GpuPreference=1;".into())))]);
        let mut all = r.note.to_string();
        for g in &r.games {
            all.push_str(&g.text);
        }
        let all = all.to_lowercase();
        for w in ["fps", "faster", "slower", "boost", "power saving", "high performance", "integrated", "dedicated", "wrong card"] {
            assert!(!all.contains(w), "{w}");
        }
        assert!(!r.games[1].text.contains("GpuPreference"), "the raw value is not interpreted or shown as advice");
    }
}
