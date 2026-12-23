//! The known-issue list as a file that can be updated without a new release.
//!
//! The list that ships inside the app always works. A newer list may be downloaded, but only when the person asks,
//! and it is used only if a detached signature made with a built-in key matches the exact bytes, it parses with
//! every entry's source, date and expiry intact, and it is not older than the list that ships. Anything else
//! (no key built in, bad signature, damaged file, older list) falls back to the shipped list and says why.
//! Entry expiry is enforced the same for both: an entry past its date is shown as possibly out of date.
//!
//! Signing keys are the release engineer's: until a key is added to `KNOWN_LIST_PUBLIC_KEYS`, no downloaded list
//! is accepted at all.

use super::known_issues::{self, IssueFile};
use ed25519_dalek::{Signature, VerifyingKey};

/// Public keys (Ed25519, 32 bytes) whose signature makes a downloaded list acceptable. Empty until the signing
/// key exists; with none, every downloaded list is refused and the shipped one is used.
pub const KNOWN_LIST_PUBLIC_KEYS: &[[u8; 32]] = &[];
/// A list is a few hundred kilobytes at most; a larger answer is not the list.
pub const MAX_LIST_BYTES: usize = 1024 * 1024;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum From {
    Shipped,
    Downloaded,
}

#[derive(Debug)]
pub struct Chosen {
    pub list: IssueFile,
    pub from: From,
    /// Why a downloaded list was not used, in plain words. `None` when nothing was offered or it was used.
    pub note: Option<&'static str>,
}

/// The exact bytes that are signed: a fixed prefix, then the list file as downloaded. Signing the bytes (not a
/// parsed copy) means no field can be changed after signing.
pub fn signed_message(list: &[u8]) -> Vec<u8> {
    let mut m = b"lathe-known-issues-v1\n".to_vec();
    m.extend_from_slice(list);
    m
}

fn signature_bytes(sig: &[u8]) -> Option<[u8; 64]> {
    if sig.len() == 64 {
        return sig.try_into().ok();
    }
    let t = std::str::from_utf8(sig).ok()?.trim();
    if t.len() != 128 || !t.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let v: Vec<u8> = (0..64).map(|i| u8::from_str_radix(&t[2 * i..2 * i + 2], 16).unwrap_or(0)).collect();
    v.try_into().ok()
}

/// Checks a downloaded list against `keys`. The signature is checked first, so a hostile file is never parsed.
pub fn verify_with(keys: &[[u8; 32]], list: &[u8], sig: &[u8]) -> Result<IssueFile, &'static str> {
    if keys.is_empty() {
        return Err("No signing key is built into this version, so a downloaded list is not used.");
    }
    if list.len() > MAX_LIST_BYTES {
        return Err("The downloaded list was far larger than expected, so it was not used.");
    }
    let sig = signature_bytes(sig).ok_or("The downloaded list's signature file is not valid, so the list was not used.")?;
    let sig = Signature::from_bytes(&sig);
    let msg = signed_message(list);
    if !keys.iter().any(|k| VerifyingKey::from_bytes(k).is_ok_and(|vk| vk.verify_strict(&msg, &sig).is_ok())) {
        return Err("The downloaded list's signature does not match, so the list was not used.");
    }
    let text = std::str::from_utf8(list).map_err(|_| "The downloaded list is not text, so it was not used.")?;
    known_issues::parse(text).map_err(|_| "The downloaded list is signed but does not pass the list checks, so it was not used.")
}

/// The list to use: the downloaded one when it verifies and is not older than the shipped one, else the shipped
/// one. `cached` is the downloaded file and its signature, if there is one. Fails only if the shipped list is broken.
pub fn choose_with(keys: &[[u8; 32]], shipped: &str, cached: Option<(&[u8], &[u8])>) -> Result<Chosen, String> {
    let base = known_issues::parse(shipped)?;
    let Some((list, sig)) = cached else { return Ok(Chosen { list: base, from: From::Shipped, note: None }) };
    match verify_with(keys, list, sig) {
        // Dates are `YYYY-MM-DD`, so they compare as text. An older signed list is a rollback to stale advice.
        Ok(d) if d.checked_on >= base.checked_on => Ok(Chosen { list: d, from: From::Downloaded, note: None }),
        Ok(_) => Ok(Chosen { list: base, from: From::Shipped, note: Some("The downloaded list is older than the one that came with this version, so it was not used.") }),
        Err(why) => Ok(Chosen { list: base, from: From::Shipped, note: Some(why) }),
    }
}

/// The app's choice, with the built-in keys and the list that ships.
pub fn choose(cached: Option<(&[u8], &[u8])>) -> Result<Chosen, String> {
    choose_with(KNOWN_LIST_PUBLIC_KEYS, known_issues::SHIPPED, cached)
}

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};

    fn key() -> SigningKey {
        let mut seed = [0u8; 32];
        getrandom::fill(&mut seed).unwrap();
        SigningKey::from_bytes(&seed)
    }
    fn list_with(checked_on: &str) -> String {
        known_issues::SHIPPED.replacen(r#""checkedOn": "2026-12-22""#, &format!(r#""checkedOn": "{checked_on}""#), 1)
    }
    fn sign(k: &SigningKey, text: &str) -> Vec<u8> {
        k.sign(&signed_message(text.as_bytes())).to_bytes().to_vec()
    }

    #[test]
    fn a_correctly_signed_newer_list_is_used() {
        let k = key();
        let text = list_with("2027-01-15");
        let c = choose_with(&[k.verifying_key().to_bytes()], known_issues::SHIPPED, Some((text.as_bytes(), &sign(&k, &text)))).unwrap();
        assert_eq!((c.from, c.note), (From::Downloaded, None));
        assert_eq!(c.list.checked_on, "2027-01-15");
        // The hex form of the signature works too.
        let hex: String = sign(&k, &text).iter().map(|b| format!("{b:02x}")).collect();
        assert_eq!(choose_with(&[k.verifying_key().to_bytes()], known_issues::SHIPPED, Some((text.as_bytes(), hex.as_bytes()))).unwrap().from, From::Downloaded);
    }

    #[test]
    fn everything_else_falls_back_to_the_shipped_list_and_says_why() {
        let (k, other) = (key(), key());
        let keys = [k.verifying_key().to_bytes()];
        let good = list_with("2027-01-15");
        let cases: Vec<(&str, Vec<u8>, Vec<u8>, &[[u8; 32]])> = vec![
            ("no key built in", good.clone().into_bytes(), sign(&k, &good), &[]),
            ("wrong key", good.clone().into_bytes(), sign(&other, &good), &keys),
            ("changed after signing", good.replace("Reported:", "Confirmed:").into_bytes(), sign(&k, &good), &keys),
            ("not a signature", good.clone().into_bytes(), b"hello".to_vec(), &keys),
            ("empty signature", good.clone().into_bytes(), vec![], &keys),
            ("signed junk", b"{not json".to_vec(), sign(&k, "{not json"), &keys),
            ("signed but an entry has no expiry", good.replacen(r#""expires""#, r#""expired""#, 1).into_bytes(), vec![], &keys),
        ];
        for (name, list, sig, ks) in cases {
            // The "no expiry" case is signed properly so only the list checks can refuse it.
            let sig = if name == "signed but an entry has no expiry" { sign(&k, std::str::from_utf8(&list).unwrap()) } else { sig };
            let c = choose_with(ks, known_issues::SHIPPED, Some((&list, &sig))).unwrap();
            assert_eq!(c.from, From::Shipped, "{name}");
            assert!(c.note.is_some(), "{name} gives a reason");
        }
    }

    #[test]
    fn an_older_signed_list_is_a_rollback_and_is_not_used() {
        let k = key();
        let old = list_with("2026-06-01");
        let c = choose_with(&[k.verifying_key().to_bytes()], known_issues::SHIPPED, Some((old.as_bytes(), &sign(&k, &old)))).unwrap();
        assert_eq!(c.from, From::Shipped);
        assert!(c.note.unwrap().contains("older"));
    }

    #[test]
    fn nothing_downloaded_means_the_shipped_list_with_no_complaint() {
        let c = choose(None).unwrap();
        assert_eq!((c.from, c.note), (From::Shipped, None));
        assert!(!c.list.issues.is_empty());
    }

    #[test]
    fn this_version_has_no_key_so_it_uses_no_downloaded_list() {
        // Until release engineering adds the key, even a well-formed list with some signature is refused.
        let k = key();
        let text = list_with("2027-01-15");
        let c = choose(Some((text.as_bytes(), &sign(&k, &text)))).unwrap();
        assert_eq!(c.from, From::Shipped);
    }

    #[test]
    fn a_huge_download_is_refused_before_it_is_parsed() {
        let k = key();
        let big = " ".repeat(MAX_LIST_BYTES + 1);
        let c = choose_with(&[k.verifying_key().to_bytes()], known_issues::SHIPPED, Some((big.as_bytes(), &sign(&k, &big)))).unwrap();
        assert_eq!(c.from, From::Shipped);
        assert!(c.note.unwrap().contains("larger"));
    }

    #[test]
    fn a_downloaded_entry_past_its_expiry_is_still_shown_as_out_of_date() {
        use crate::scan::{parse_time, FactFile, Facts};
        let k = key();
        // Every entry of the newer list expires on 2027-02-01; the scan is later than that.
        let mut text = list_with("2027-01-15");
        let v: serde_json::Value = serde_json::from_str(&text).unwrap();
        let mut v = v;
        for i in v["issues"].as_array_mut().unwrap() {
            i["expires"] = "2027-02-01".into();
        }
        text = v.to_string();
        let c = choose_with(&[k.verifying_key().to_bytes()], known_issues::SHIPPED, Some((text.as_bytes(), &sign(&k, &text)))).unwrap();
        assert_eq!(c.from, From::Downloaded);
        let file: FactFile = serde_json::from_str(r#"{"format":"pcopti.facts","version":1,"facts":[{"id":"sys.windows.build","value":"26200.7623","state":"ok","source":"t","readAt":"2027-03-01T00:00:00Z","observedAt":null,"privacy":"send","policy":null,"note":null},{"id":"sys.gpu.name#gpu-1","value":"NVIDIA GeForce RTX 4070","state":"ok","source":"t","readAt":"2027-03-01T00:00:00Z","observedAt":null,"privacy":"send","policy":null,"note":null}]}"#).unwrap();
        let f = Facts::new(&file, parse_time("2027-03-01T00:00:00Z").unwrap());
        let results = known_issues::evaluate(&c.list, &f);
        assert!(!results.is_empty() && results.iter().all(|r| r.status != known_issues::Status::Reported), "an expired entry never shows as current");
    }
}
