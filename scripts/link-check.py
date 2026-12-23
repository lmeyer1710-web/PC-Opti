#!/usr/bin/env python3
"""Checks that the web links Lathe's sources and docs point to still load. Report only: the exit code is 0 whatever it finds.

It reads these files and nothing else:
  * docs/**/*.md and README.md
  * Rust sources under crates/ (links written as string literals: sources of rules, advice and known issues)
  * known-issue and upscaler JSON under crates/*/assets/

Links that cannot be checked from a build machine (example.invalid, localhost, GitHub release downloads) are skipped. One GET per
distinct address, with a short timeout and a plain User-Agent; nothing but the request is sent.

  python3 -I scripts/link-check.py [--root .] [--markdown report.md]
"""
import argparse
import pathlib
import re
import sys
import urllib.error
import urllib.request

URL = re.compile(r"https?://[^\s)>\"'`\]\\,;]+")
SKIP = ("example.invalid", "example.com", "localhost", "127.0.0.1", "schemas.microsoft.com", "www.w3.org")
FILES = ("docs/**/*.md", "README.md", "crates/**/src/**/*.rs", "crates/*/assets/*.json")


def clean(url):
    return url.rstrip(".:!?")


def skipped(url):
    return any(h in url for h in SKIP) or "/releases/download/" in url or "{" in url or "}" in url


def collect(root):
    """Maps each checkable address to the sorted files that mention it."""
    found = {}
    for pattern in FILES:
        for path in sorted(root.glob(pattern)):
            if "target" in path.parts or "node_modules" in path.parts or not path.is_file():
                continue
            text = path.read_text(encoding="utf-8", errors="replace")
            for m in URL.finditer(text):
                url = clean(m.group(0))
                if not skipped(url):
                    found.setdefault(url, set()).add(path.relative_to(root).as_posix())
    return {u: sorted(f) for u, f in sorted(found.items())}


def probe(url, timeout=15):
    """None when the page loads, otherwise a short reason."""
    req = urllib.request.Request(url, headers={"User-Agent": "lathe-link-check"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return None if r.status < 400 else f"HTTP {r.status}"
    except urllib.error.HTTPError as e:
        # 403 and 429 mean the site answered but refuses build machines: not a dead link.
        return None if e.code in (403, 429) else f"HTTP {e.code}"
    except Exception as e:  # noqa: BLE001 - any failure to connect is a finding, not a crash
        return type(e).__name__


def report(found, problems):
    out = [f"Checked {len(found)} links; {len(problems)} did not load.", ""]
    for url, why in problems:
        out.append(f"- {url}: {why}  (in {', '.join(found[url])})")
    if not problems:
        out.append("All links loaded.")
    return "\n".join(out) + "\n"


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=".")
    ap.add_argument("--markdown", help="also write the report to this file")
    args = ap.parse_args(argv)
    root = pathlib.Path(args.root)
    found = collect(root)
    problems = [(u, why) for u in found if (why := probe(u))]
    text = report(found, problems)
    sys.stdout.write(text)
    if args.markdown:
        pathlib.Path(args.markdown).write_text(text, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
