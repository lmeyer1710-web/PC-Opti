//! The USB speed map: a tree of controllers, hubs and devices, and a hint where something that can run faster is
//! running at USB 2.0 speed or below.
//!
//! Pure logic. The platform layer fills the tree; this module only checks it. A device carries no serial number, and
//! nothing here reads one. A hint is a place to look, never a diagnosis: Windows says what speed a port negotiated, not why.

use serde::Serialize;

/// The speed a port negotiated, or the best a device says it can do.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Speed {
    Unknown,
    /// 1.5 Mbit/s
    Low,
    /// 12 Mbit/s
    Full,
    /// 480 Mbit/s, "USB 2.0"
    High,
    /// 5 Gbit/s, "USB 3.0"
    Super,
    /// 10 Gbit/s and up
    SuperPlus,
}

impl Speed {
    pub fn label(self) -> &'static str {
        match self {
            Speed::Unknown => "speed not reported",
            Speed::Low => "USB 1.x low speed",
            Speed::Full => "USB 1.x full speed",
            Speed::High => "USB 2.0 speed",
            Speed::Super => "USB 3 speed (5 Gbit/s)",
            Speed::SuperPlus => "USB 3.1 or faster",
        }
    }
    /// Known to be below SuperSpeed.
    fn is_slow(self) -> bool {
        matches!(self, Speed::Low | Speed::Full | Speed::High)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Kind {
    Controller,
    Hub,
    Device,
}

/// One node. `parent` is an index into the same list; a controller has none.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Node {
    pub kind: Kind,
    pub parent: Option<usize>,
    /// The product name Windows shows. Never a serial number, instance path or any id of the person.
    pub name: String,
    /// What the port negotiated.
    pub speed: Speed,
    /// The best the device itself says it supports, when Windows says.
    pub capable: Speed,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Hint {
    pub node: usize,
    pub text: String,
}

/// The things that most often hold a capable device at USB 2.0 speed. A list of places to look.
const CAUSES: [&str; 4] = ["a cable that only carries USB 2.0 or is worn", "a port on the PC that is USB 2.0 only", "the USB 3 driver or BIOS routing for that port", "the device being plugged in through a hub"];

fn path_hubs(nodes: &[Node], mut at: usize) -> Vec<usize> {
    let mut hubs = Vec::new();
    // The depth limit keeps a broken tree (a parent loop) from running forever.
    for _ in 0..nodes.len() {
        match nodes[at].parent {
            Some(p) if p < nodes.len() => {
                if nodes[p].kind == Kind::Hub {
                    hubs.push(p);
                }
                at = p;
            }
            _ => break,
        }
    }
    hubs
}

/// One hint for each device that says it supports SuperSpeed or better but is running below it.
/// A device whose own capability is not reported gets no hint: nothing is guessed.
pub fn hints(nodes: &[Node]) -> Vec<Hint> {
    let mut out = Vec::new();
    for (i, n) in nodes.iter().enumerate() {
        if n.kind != Kind::Device || !n.speed.is_slow() || n.capable < Speed::Super {
            continue;
        }
        let slow_hubs: Vec<&str> = path_hubs(nodes, i).into_iter().filter(|&h| nodes[h].speed.is_slow()).map(|h| nodes[h].name.as_str()).collect();
        let mut text = format!("{} says it supports USB 3 but is running at {}. ", n.name, n.speed.label());
        if let Some(h) = slow_hubs.first() {
            text.push_str(&format!("It sits behind {h}, which is itself running at {}; that is the likeliest place to look. ", nodes_speed_label(nodes, h)));
        }
        text.push_str(&format!("Things that can cause this: {}. This is a hint, not a diagnosis; Windows reports the speed, not the reason.", CAUSES.join(", ")));
        out.push(Hint { node: i, text });
    }
    out
}

fn nodes_speed_label(nodes: &[Node], name: &str) -> &'static str {
    nodes.iter().find(|n| n.name == name).map(|n| n.speed.label()).unwrap_or("a slower speed")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn n(kind: Kind, parent: Option<usize>, name: &str, speed: Speed, capable: Speed) -> Node {
        Node { kind, parent, name: name.into(), speed, capable }
    }

    #[test]
    fn a_capable_device_at_usb2_speed_gets_a_hint_that_says_it_is_not_a_diagnosis() {
        let t = vec![n(Kind::Controller, None, "Host", Speed::SuperPlus, Speed::SuperPlus), n(Kind::Device, Some(0), "Sample SSD", Speed::High, Speed::Super)];
        let h = hints(&t);
        assert_eq!(h.len(), 1);
        assert_eq!(h[0].node, 1);
        assert!(h[0].text.contains("hint, not a diagnosis"));
        assert!(h[0].text.contains("cable"));
    }

    #[test]
    fn a_device_at_its_own_best_speed_or_with_no_reported_capability_gets_nothing() {
        let t = vec![
            n(Kind::Controller, None, "Host", Speed::Super, Speed::Super),
            n(Kind::Device, Some(0), "Mouse", Speed::Full, Speed::Full),
            n(Kind::Device, Some(0), "Fast drive", Speed::Super, Speed::Super),
            n(Kind::Device, Some(0), "Mystery", Speed::High, Speed::Unknown),
        ];
        assert!(hints(&t).is_empty());
    }

    #[test]
    fn a_slow_hub_in_the_path_is_named_first() {
        let t = vec![
            n(Kind::Controller, None, "Host", Speed::Super, Speed::Super),
            n(Kind::Hub, Some(0), "Old hub", Speed::High, Speed::High),
            n(Kind::Device, Some(1), "Sample SSD", Speed::High, Speed::Super),
        ];
        let h = hints(&t);
        assert!(h[0].text.contains("behind Old hub"));
    }

    #[test]
    fn a_fast_hub_is_not_blamed() {
        let t = vec![
            n(Kind::Controller, None, "Host", Speed::Super, Speed::Super),
            n(Kind::Hub, Some(0), "Good hub", Speed::Super, Speed::Super),
            n(Kind::Device, Some(1), "Sample SSD", Speed::High, Speed::Super),
        ];
        assert!(!hints(&t)[0].text.contains("behind"));
    }

    #[test]
    fn a_parent_loop_does_not_hang() {
        let t = vec![n(Kind::Hub, Some(1), "A", Speed::High, Speed::High), n(Kind::Device, Some(0), "B", Speed::High, Speed::Super)];
        let _ = hints(&t);
    }

    #[test]
    fn no_text_gives_a_speed_figure_or_tells_the_person_to_buy() {
        let t = vec![n(Kind::Device, None, "X", Speed::High, Speed::Super)];
        let text = hints(&t)[0].text.to_lowercase();
        for w in ["faster than", "mb/s", "buy", "replace", "will fix"] {
            assert!(!text.contains(w), "{w}");
        }
    }
}
