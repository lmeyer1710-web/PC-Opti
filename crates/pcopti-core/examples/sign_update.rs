//! Release signing tool. Run it on a machine you trust; the private key never goes into the repository.
//!
//!   cargo run -p pcopti-core --example sign_update -- keygen <private-key-file>
//!       writes a new private key (hex) and prints the public key as a Rust array for UPDATE_PUBLIC_KEYS
//!   cargo run -p pcopti-core --example sign_update -- sign <private-key-file> <tag> <installer> <out.sig>
//!   cargo run -p pcopti-core --example sign_update -- verify <public-key-hex> <tag> <installer> <sig-file>
//!
//! The key can also come from the environment variable LATHE_SIGNING_KEY (hex) instead of a file.
use ed25519_dalek::{Signer, SigningKey};
use pcopti_core::updates::{signed_message, verify_signature_with};
use sha2::{Digest, Sha256};

fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}
fn unhex(s: &str) -> Vec<u8> {
    let s = s.trim();
    assert!(s.len() % 2 == 0 && s.bytes().all(|b| b.is_ascii_hexdigit()), "not hex");
    (0..s.len() / 2).map(|i| u8::from_str_radix(&s[2 * i..2 * i + 2], 16).unwrap()).collect()
}
fn sha(path: &str) -> String {
    hex(&Sha256::digest(std::fs::read(path).expect("read installer")))
}
fn file_name(path: &str) -> String {
    std::path::Path::new(path).file_name().unwrap().to_string_lossy().into_owned()
}
fn load_key(arg: &str) -> SigningKey {
    let text = std::env::var("LATHE_SIGNING_KEY").unwrap_or_else(|_| std::fs::read_to_string(arg).expect("read key file"));
    let seed: [u8; 32] = unhex(&text).try_into().expect("key must be 32 bytes");
    SigningKey::from_bytes(&seed)
}

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    match a.iter().map(String::as_str).collect::<Vec<_>>().as_slice() {
        ["keygen", out] => {
            assert!(!std::path::Path::new(out).exists(), "refusing to overwrite {out}");
            let mut seed = [0u8; 32];
            getrandom::fill(&mut seed).unwrap();
            std::fs::write(out, hex(&seed)).unwrap();
            let pk = SigningKey::from_bytes(&seed).verifying_key().to_bytes();
            println!("private key written to {out} (keep it OFF GitHub, back it up)");
            println!("public key (hex): {}", hex(&pk));
            println!("UPDATE_PUBLIC_KEYS entry: {:?},", pk);
        }
        ["sign", key, tag, installer, out] => {
            let sig = load_key(key).sign(&signed_message(tag, &file_name(installer), &sha(installer)));
            std::fs::write(out, sig.to_bytes()).unwrap();
            println!("signed {} as {tag}: {out}", file_name(installer));
        }
        ["verify", pubkey, tag, installer, sig] => {
            let pk: [u8; 32] = unhex(pubkey).try_into().expect("public key must be 32 bytes");
            let r = verify_signature_with(&[pk], tag, &file_name(installer), &sha(installer), &std::fs::read(sig).unwrap());
            match r {
                Ok(()) => println!("signature OK"),
                Err(e) => {
                    eprintln!("{e}");
                    std::process::exit(1)
                }
            }
        }
        _ => {
            eprintln!("usage: keygen <file> | sign <keyfile> <tag> <installer> <out.sig> | verify <pubkey-hex> <tag> <installer> <sig>");
            std::process::exit(2)
        }
    }
}
