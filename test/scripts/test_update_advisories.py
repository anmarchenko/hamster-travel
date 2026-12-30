from datetime import datetime, timedelta, timezone
import unittest

from scripts.update_advisories import snapshot


class AdvisoryTest(unittest.TestCase):
    now = datetime(2026, 12, 30, 12, tzinfo=timezone.utc)
    headers = "HTTP/2 200\ndate: Wed, 30 Dec 2026 12:00:00 GMT\n"
    row = """<tr><td><a href="https://travel.gc.ca/destinations/example">Example</a></td>
             <td><div><p>Exercise normal security precautions</p></div></td>
             <td class="timestamp"><p>2026-12-29 12:10</p></td></tr>"""

    def test_levels_and_regional_warnings(self):
        for label, level in [
            ("Exercise normal security precautions", "normal"),
            ("Exercise a high degree of caution", "caution"),
            ("Avoid non-essential travel", "avoid_nonessential"),
            ("Avoid all travel", "avoid"),
        ]:
            for suffix in ["", " (with regional advisories)"]:
                row = self.row.replace("Exercise normal security precautions", label + suffix)
                result = snapshot(self.headers, row, {"example"}, {}, self.now)
                self.assertEqual(result["checked"], "2026-12-30")
                self.assertEqual(result["reports"]["example"], dict(
                    level=level, regional=bool(suffix), updated="2026-12-29"))

    def test_incomplete_or_changed_table_fails(self):
        for source in ["", self.row * 2, self.row.replace("normal", "unknown"),
                       self.row.replace("2026-12-29", "2026-12-31")]:
            with self.assertRaises(ValueError):
                snapshot(self.headers, source, {"example"}, {}, self.now)
        with self.assertRaises(ValueError):
            snapshot(self.headers, self.row, {"example", "missing"}, {}, self.now)

    def test_rejects_bad_response_and_rollback(self):
        for offset in [-1, 3601]:
            with self.assertRaises(ValueError):
                snapshot(self.headers, self.row, {"example"}, {}, self.now + timedelta(seconds=offset))
        for header in ["HTTP/2 200", self.headers.replace("200", "503")]:
            with self.assertRaises(ValueError):
                snapshot(header, self.row, {"example"}, {}, self.now)
        previous = {"reports": {"example": {"updated": "2026-12-30"}}}
        with self.assertRaises(ValueError):
            snapshot(self.headers, self.row, {"example"}, previous, self.now)
