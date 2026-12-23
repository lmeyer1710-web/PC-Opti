#!/usr/bin/env python3
"""Lists known-issue entries a person should look at again. It reads the list and never edits it.

An entry is listed when:
  * it has expired (from the day after its `expires` date, the same rule the app uses),
  * it expires within --within days (default 30), or
  * with --check-links, its source page no longer loads (an HTTP error, or no answer within the timeout).

The report is for a human to review; the exit code is always 0 unless the arguments or the file are unusable (2).
Links are fetched only when --check-links is given, one GET per entry, and nothing is sent but the request itself.

  python3 -I scripts/stale-known-issues.py path/to/known-issues.json [--within 30] [--today YYYY-MM-DD] [--check-links]
"""
import argparse
import datetime
import json
import sys
import urllib.error
import urllib.request


def parse_day(text):
    try:
        return datetime.date.fromisoformat(text)
    except (TypeError, ValueError):
        return None


def review_items(doc, today, within):
    """(id, reason, detail) for each entry that is expired or close to expiring, oldest expiry first."""
    out = []
    for issue in doc.get("issues", []):
        ident = issue.get("id", "?")
        exp = parse_day(issue.get("expires"))
        if exp is None:
            out.append((ident, "no-expiry", "the entry has no usable expires date"))
        elif today > exp:
            out.append((ident, "expired", f"expired {exp.isoformat()} ({(today - exp).days} days ago)"))
        elif (exp - today).days <= within:
            out.append((ident, "expiring", f"expires {exp.isoformat()} (in {(exp - today).days} days)"))
    order = {"no-expiry": 0, "expired": 1, "expiring": 2}
    out.sort(key=lambda r: (order[r[1]], r[2]))
    return out


def link_problem(url, timeout=10):
    """None when the page loads, otherwise a short reason. A network failure is reported, never raised."""
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "stale-known-issues-check"})
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return None if r.status < 400 else f"HTTP {r.status}"
    except urllib.error.HTTPError as e:
        return f"HTTP {e.code}"
    except (urllib.error.URLError, OSError, ValueError) as e:
        return f"no answer ({type(e).__name__})"


def broken_links(doc, probe=link_problem):
    out = []
    for issue in doc.get("issues", []):
        src = issue.get("source") or {}
        url = src.get("url")
        if not url:
            out.append((issue.get("id", "?"), "no-source", "the entry has no source link"))
            continue
        why = probe(url)
        if why:
            out.append((issue.get("id", "?"), "source-gone", f"{url}: {why}"))
    return out


def report(doc, today, within, check_links=False, probe=link_problem):
    items = review_items(doc, today, within)
    if check_links:
        items += broken_links(doc, probe)
    lines = [f"Known-issue review, {today.isoformat()}: list checked on {doc.get('checkedOn', '?')}, {len(doc.get('issues', []))} entries."]
    if not items:
        lines.append("Nothing to review.")
    for ident, reason, detail in items:
        lines.append(f"- {ident}: {reason}: {detail}")
    lines.append("This report never edits the list; a person decides what to renew, change or remove.")
    return "\n".join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("path")
    ap.add_argument("--within", type=int, default=30, help="also list entries that expire within this many days")
    ap.add_argument("--today", help="YYYY-MM-DD, for repeatable runs")
    ap.add_argument("--check-links", action="store_true", help="fetch each source link once and list those that no longer load")
    args = ap.parse_args(argv)
    today = parse_day(args.today) if args.today else datetime.date.today()
    if today is None:
        print("--today is not a date", file=sys.stderr)
        return 2
    try:
        with open(args.path, encoding="utf-8") as f:
            doc = json.load(f)
    except (OSError, ValueError) as e:
        print(f"cannot read {args.path}: {e}", file=sys.stderr)
        return 2
    if not isinstance(doc, dict) or doc.get("format") != "pcopti.known-issues":
        print(f"{args.path} is not a pcopti.known-issues list", file=sys.stderr)
        return 2
    print(report(doc, today, args.within, args.check_links))
    return 0


if __name__ == "__main__":
    sys.exit(main())
