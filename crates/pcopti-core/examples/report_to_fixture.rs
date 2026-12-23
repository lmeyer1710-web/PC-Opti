//! Turns a real scan into a regression fixture with a draft of the expected findings.
//!
//!   cargo run -p pcopti-core --example report_to_fixture -- <facts.json> <name> [--private WORD]...
//!
//! Writes tests/fixtures/pcs/<name>.json and <name>.expect.json. It never replaces a file. Names, addresses and local-only
//! facts are removed first; your user name, PC name and domain are removed too, and `--private` adds more words. Read
//! the .expect.json before you commit it: it holds what the rules said, which may be wrong.
use std::io::Write;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.len() < 2 {
        eprintln!("usage: report_to_fixture <facts.json> <name> [--private WORD]...");
        std::process::exit(2);
    }
    let (input, name) = (&args[0], &args[1]);
    if !name.chars().all(|c| c.is_ascii_alphanumeric() || c == '-') || name.is_empty() {
        eprintln!("The name may hold letters, digits and dashes only.");
        std::process::exit(2);
    }
    let mut private: Vec<String> = ["USERNAME", "USER", "COMPUTERNAME", "HOSTNAME", "USERDOMAIN"].iter().filter_map(|k| std::env::var(k).ok()).collect();
    let mut it = args[2..].iter();
    while let Some(a) = it.next() {
        if a == "--private" {
            private.extend(it.next().cloned());
        }
    }
    let raw = std::fs::read_to_string(input).unwrap_or_else(|e| {
        eprintln!("Could not read {input}: {e}");
        std::process::exit(1);
    });
    let out = pcopti_core::scan::make_fixture(&raw, &private).unwrap_or_else(|e| {
        eprintln!("{e}");
        std::process::exit(1);
    });
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs");
    for (file, text) in [(format!("{name}.json"), &out.fixture_json), (format!("{name}.expect.json"), &out.expect_json)] {
        let path = dir.join(&file);
        let mut f = std::fs::OpenOptions::new().write(true).create_new(true).open(&path).unwrap_or_else(|e| {
            eprintln!("Could not create {}: {e} (an existing file is never replaced)", path.display());
            std::process::exit(1);
        });
        f.write_all(text.as_bytes()).expect("write");
        println!("wrote {}", path.display());
    }
    for n in &out.notes {
        println!("note: {n}");
    }
    println!("Next: read {name}.expect.json against the facts, fix what is wrong, then run `cargo test -p pcopti-core`.");
}
