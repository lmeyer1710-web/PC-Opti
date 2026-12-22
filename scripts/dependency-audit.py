#!/usr/bin/env python3
"""Dependency safety check for CI. Warnings first.

Reads `npm audit --json` and `cargo deny --format json check advisories` output, prints every advisory as a warning
(GitHub Actions `::warning::` lines), and exits 1 ONLY when an advisory is a known-exploited vulnerability: one whose
CVE alias is in CISA's Known Exploited Vulnerabilities list. Everything else stays a warning.

Usage: dependency-audit.py [--npm FILE] [--cargo FILE]
"""
import json
import sys
import urllib.request

KEV_URL = "https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json"
OSV_URL = "https://api.osv.dev/v1/vulns/"


def fetch_json(url):
    with urllib.request.urlopen(url, timeout=30) as r:  # noqa: S310 - fixed https URLs only
        return json.load(r)


def npm_advisories(doc):
    """Advisory ids (GHSA-...) and the package they hit, from `npm audit --json`."""
    out = []
    for name, v in (doc.get("vulnerabilities") or {}).items():
        for via in v.get("via", []):
            if isinstance(via, dict) and via.get("url"):
                out.append((via["url"].rstrip("/").split("/")[-1], name, via.get("severity", "")))
    return out


def cargo_advisories(text):
    """RUSTSEC ids and the crate, from cargo-deny's JSON lines (one object per line)."""
    out = []
    for line in text.splitlines():
        try:
            d = json.loads(line)
        except ValueError:
            continue
        adv = (d.get("fields") or {}).get("advisory") or {}
        if adv.get("id"):
            pkgs = [g.get("Krate", {}).get("name", "") for g in (d.get("fields") or {}).get("graphs", [])]
            out.append((adv["id"], ",".join(p for p in pkgs if p) or adv.get("package", ""), adv.get("severity") or ""))
    return out


def known_exploited(advisories, kev_ids, aliases_of):
    """The advisories whose aliases include a CVE in the KEV list."""
    hits = []
    for adv_id, pkg, _sev in advisories:
        cves = {a for a in [adv_id, *aliases_of(adv_id)] if a.startswith("CVE-")}
        if cves & kev_ids:
            hits.append((adv_id, pkg, sorted(cves & kev_ids)))
    return hits


def osv_aliases(adv_id):
    try:
        return fetch_json(OSV_URL + adv_id).get("aliases", [])
    except Exception as e:  # a lookup that fails must not fail the build
        print(f"::warning::could not look up {adv_id}: {e}")
        return []


def main(argv):
    npm, cargo = None, None
    for i, a in enumerate(argv):
        if a == "--npm":
            npm = argv[i + 1]
        if a == "--cargo":
            cargo = argv[i + 1]
    advisories = []
    if npm:
        advisories += npm_advisories(json.load(open(npm)))
    if cargo:
        text = open(cargo).read()
        if not text.strip():
            print("::warning::cargo-deny wrote no output, so Rust advisories were not checked (is the JSON layout or the install broken?)")
        advisories += cargo_advisories(text)
    for adv_id, pkg, sev in advisories:
        print(f"::warning::{adv_id} in {pkg} ({sev or 'severity unknown'})")
    if not advisories:
        print("No known advisories.")
        return 0
    try:
        kev = {v["cveID"] for v in fetch_json(KEV_URL).get("vulnerabilities", [])}
    except Exception as e:
        print(f"::warning::could not read the known-exploited list, so nothing can fail the build: {e}")
        return 0
    hits = known_exploited(advisories, kev, osv_aliases)
    for adv_id, pkg, cves in hits:
        print(f"::error::{adv_id} in {pkg} is a known exploited vulnerability ({', '.join(cves)})")
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
