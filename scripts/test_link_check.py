import importlib.util
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("lc", pathlib.Path(__file__).with_name("link-check.py"))
lc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lc)


class Collect(unittest.TestCase):
    def test_finds_links_in_docs_and_rust_and_skips_the_unusable_ones(self):
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            (root / "docs").mkdir()
            (root / "docs" / "a.md").write_text("See [x](https://learn.microsoft.com/a/b). Also https://example.invalid/z and https://github.com/o/r/releases/download/v1/x.exe.")
            (root / "crates" / "c" / "src").mkdir(parents=True)
            (root / "crates" / "c" / "src" / "lib.rs").write_text('const S: &str = "https://support.microsoft.com/kb/1";\n// https://learn.microsoft.com/a/b.\n')
            got = lc.collect(root)
            self.assertEqual(got, {"https://learn.microsoft.com/a/b": ["crates/c/src/lib.rs", "docs/a.md"], "https://support.microsoft.com/kb/1": ["crates/c/src/lib.rs"]})

    def test_report_lists_each_problem_with_where_it_is_used_and_says_when_all_loaded(self):
        found = {"https://a.test/x": ["docs/a.md"], "https://b.test/y": ["README.md", "docs/b.md"]}
        text = lc.report(found, [("https://b.test/y", "HTTP 404")])
        self.assertIn("Checked 2 links; 1 did not load.", text)
        self.assertIn("- https://b.test/y: HTTP 404  (in README.md, docs/b.md)", text)
        self.assertIn("All links loaded.", lc.report(found, []))

    def test_exit_code_is_zero_even_when_links_are_dead(self):
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            (root / "README.md").write_text("https://dead.test/page")
            orig = lc.probe
            lc.probe = lambda url, timeout=15: "HTTP 404"
            try:
                self.assertEqual(lc.main(["--root", d]), 0)
            finally:
                lc.probe = orig


if __name__ == "__main__":
    unittest.main()
