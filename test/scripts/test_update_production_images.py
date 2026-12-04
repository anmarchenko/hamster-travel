"""Regression tests: python3 -m unittest discover -s test/scripts -v."""

import json
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch


updater = runpy.run_path(str(Path(__file__).resolve().parents[2] / "scripts/update-production-images"))
latest_release = updater["latest_release"]


def release(tag, **flags):
    return {"tag_name": tag, "draft": False, "prerelease": False, **flags}


class LatestReleaseTest(unittest.TestCase):
    def select(self, releases, prefix="OTP-"):
        with patch.dict(latest_release.__globals__, fetch=lambda url: json.dumps(releases)):
            return latest_release("example/repo", prefix)

    def test_older_branch_patch_does_not_hide_newest_stable_version(self):
        self.assertEqual(self.select([
            release("OTP-27.3.4.20"), release("OTP-29.1.3"), release("OTP-28.5.0.9")
        ]), "29.1.3")

    def test_compares_versions_numerically(self):
        self.assertEqual(self.select([release("OTP-29.1.9"), release("OTP-29.1.10")]), "29.1.10")

    def test_ignores_drafts_prereleases_and_unrelated_tags(self):
        self.assertEqual(self.select([
            release("OTP-30.0", draft=True), release("OTP-30.0", prerelease=True),
            release("OTP-30.0-rc1"), release("other-99.0"), release("OTP-29.1.3")
        ]), "29.1.3")

    def test_supports_elixir_prefix(self):
        self.assertEqual(self.select([release("v1.9.0"), release("v1.20.5")], "v"), "1.20.5")

    def test_scans_all_pages(self):
        urls = []
        pages = [[release("OTP-27.3.4.20")] * 100, [release("OTP-29.1.3")]]

        def fetch(url):
            urls.append(url)
            return json.dumps(pages[len(urls) - 1])

        with patch.dict(latest_release.__globals__, fetch=fetch):
            self.assertEqual(latest_release("erlang/otp", "OTP-"), "29.1.3")
        self.assertEqual(urls, [
            "https://api.github.com/repos/erlang/otp/releases?per_page=100&page=1",
            "https://api.github.com/repos/erlang/otp/releases?per_page=100&page=2",
        ])

    def test_fails_when_no_stable_release_exists(self):
        for releases in [[], [release("OTP-30.0", prerelease=True)]]:
            with self.subTest(releases=releases), self.assertRaisesRegex(ValueError, "No stable releases"):
                self.select(releases)


if __name__ == "__main__":
    unittest.main()
