import runpy
import unittest
from pathlib import Path


history = runpy.run_path(str(Path(__file__).with_name("generate-update-history.py")))["history"]


class UpdateHistoryTests(unittest.TestCase):
    def test_published_versions_keep_dates_and_localized_notes(self):
        rows = [
            ("v2.0.0", "2027-01-01T01:00:00Z", "- **ui**: Changes (#80)\n- Another fix\n---\n- checksum"),
            ("v1.9.0", "2026-12-03T10:00:00Z", None),
            ("v2.1.0-beta", "2027-01-02", ""),
            ("v2.2.0", None, ""),
        ]
        highlights = {"#80": ["Shortcut change", "快捷键调整"], "v1.9.0": [["Default shortcut", "默认快捷键"]]}
        releases = list(history(rows, highlights))
        self.assertEqual([r["version"] for r in releases], ["2.0.0", "1.9.0"])
        self.assertEqual(releases[0]["date"], "2027-01-01")
        self.assertEqual(releases[0]["zh"], ["快捷键调整", "Another fix"])
        self.assertEqual(releases[1]["en"], ["Default shortcut"])
