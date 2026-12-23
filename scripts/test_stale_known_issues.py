import datetime
import importlib.util
import json
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("stale", pathlib.Path(__file__).with_name("stale-known-issues.py"))
stale = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stale)

TODAY = datetime.date(2026, 12, 23)


def entry(ident, expires, url="https://example.invalid/a"):
    return {"id": ident, "source": {"title": "t", "url": url, "date": "2026-12-01"}, "expires": expires}


def doc(*issues):
    return {"format": "pcopti.known-issues", "version": 1, "checkedOn": "2026-12-22", "issues": list(issues)}


class Stale(unittest.TestCase):
    def test_expired_expiring_and_fine_entries(self):
        d = doc(entry("fine", "2027-06-01"), entry("soon", "2027-01-10"), entry("gone", "2026-12-01"), entry("today", "2026-12-23"))
        got = {i: r for i, r, _ in stale.review_items(d, TODAY, 30)}
        self.assertEqual(got, {"soon": "expiring", "gone": "expired", "today": "expiring"})
        self.assertEqual(stale.review_items(d, TODAY, 0), [("gone", "expired", "expired 2026-12-01 (22 days ago)"), ("today", "expiring", "expires 2026-12-23 (in 0 days)")])

    def test_an_entry_with_no_usable_date_is_listed_first(self):
        d = doc(entry("old", "2026-01-01"), entry("bad", "soon"))
        self.assertEqual([r[0] for r in stale.review_items(d, TODAY, 30)], ["bad", "old"])

    def test_links_are_only_probed_when_asked_and_a_failure_is_listed(self):
        d = doc(entry("a", "2027-06-01", "https://example.invalid/ok"), entry("b", "2027-06-01", "https://example.invalid/gone"))
        calls = []
        probe = lambda url: calls.append(url) or (None if url.endswith("ok") else "HTTP 404")
        self.assertNotIn("source-gone", stale.report(d, TODAY, 30, check_links=False, probe=probe))
        self.assertEqual(calls, [])
        text = stale.report(d, TODAY, 30, check_links=True, probe=probe)
        self.assertIn("b: source-gone: https://example.invalid/gone: HTTP 404", text)
        self.assertNotIn("a: source-gone", text)

    def test_a_network_failure_is_reported_not_raised(self):
        def refuse(*a, **k):
            raise OSError("offline")

        real = stale.urllib.request.urlopen
        stale.urllib.request.urlopen = refuse
        try:
            self.assertEqual(stale.link_problem("https://example.invalid/x"), "no answer (OSError)")
        finally:
            stale.urllib.request.urlopen = real

    def test_it_never_edits_the_list(self):
        with tempfile.TemporaryDirectory() as t:
            p = pathlib.Path(t) / "k.json"
            text = json.dumps(doc(entry("gone", "2026-12-01")))
            p.write_text(text)
            self.assertEqual(stale.main([str(p), "--today", "2026-12-23"]), 0)
            self.assertEqual(p.read_text(), text)

    def test_a_wrong_file_or_date_is_an_error(self):
        with tempfile.TemporaryDirectory() as t:
            p = pathlib.Path(t) / "k.json"
            p.write_text('{"format": "other"}')
            self.assertEqual(stale.main([str(p)]), 2)
            self.assertEqual(stale.main([str(p), "--today", "nope"]), 2)
            self.assertEqual(stale.main([str(pathlib.Path(t) / "missing.json")]), 2)


if __name__ == "__main__":
    unittest.main()
