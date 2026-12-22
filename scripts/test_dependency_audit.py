import importlib.util
import json
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("audit", pathlib.Path(__file__).with_name("dependency-audit.py"))
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)


class Audit(unittest.TestCase):
    def test_npm_ids_come_from_the_advisory_urls(self):
        doc = {"vulnerabilities": {"left-pad": {"via": [{"url": "https://github.com/advisories/GHSA-aaaa-bbbb-cccc", "severity": "high"}, "other-pkg"]}}}
        self.assertEqual(audit.npm_advisories(doc), [("GHSA-aaaa-bbbb-cccc", "left-pad", "high")])

    def test_cargo_deny_lines(self):
        line = json.dumps({"fields": {"advisory": {"id": "RUSTSEC-2024-0001", "severity": None}, "graphs": [{"Krate": {"name": "smallvec"}}]}})
        self.assertEqual(audit.cargo_advisories("not json\n" + line), [("RUSTSEC-2024-0001", "smallvec", "")])

    def test_only_a_listed_exploited_cve_fails(self):
        adv = [("GHSA-1", "a", ""), ("RUSTSEC-2", "b", "")]
        aliases = {"GHSA-1": ["CVE-2024-1111"], "RUSTSEC-2": ["CVE-2024-2222"]}
        hits = audit.known_exploited(adv, {"CVE-2024-2222"}, lambda i: aliases.get(i, []))
        self.assertEqual(hits, [("RUSTSEC-2", "b", ["CVE-2024-2222"])])
        self.assertEqual(audit.known_exploited(adv, set(), lambda i: aliases.get(i, [])), [])

    def test_a_failed_lookup_never_fails_the_build(self):
        audit.fetch_json = lambda url: (_ for _ in ()).throw(OSError("offline"))
        self.assertEqual(audit.osv_aliases("GHSA-x"), [])
        self.assertEqual(audit.main([]), 0)


if __name__ == "__main__":
    unittest.main()
