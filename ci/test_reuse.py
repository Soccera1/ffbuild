import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import reuse


class ReuseTests(unittest.TestCase):
    def setUp(self):
        self.sources = {
            "desktop": {"repo": "mozilla-firefox/firefox", "sha": "a" * 40},
            "android": {"repo": "mozilla-firefox/firefox", "sha": "b" * 40},
            "ios": {"repo": "mozilla-mobile/firefox-ios", "sha": "c" * 40},
        }

    def test_matching_is_per_source_family(self):
        previous = dict(self.sources, ios={"repo": "mozilla-mobile/firefox-ios", "sha": "d" * 40})
        for name in reuse.FILES:
            self.assertEqual(reuse.matches(name, self.sources, previous), not name.startswith("ios-"))
        previous["desktop"] = {"repo": "another/firefox", "sha": "a" * 40}
        self.assertFalse(reuse.matches("linux-amd64", self.sources, previous))
        self.assertFalse(reuse.matches("windows-aarch64", self.sources, {}))

    def test_reject_bad_checksum_and_reuse_only_matching_target(self):
        data = b"koly" + bytes(508)
        digest = hashlib.sha512(data).hexdigest()

        def download(tag, directory, filename):
            path = directory / filename
            path.write_bytes(data)
            return path

        missing = {"macos-amd64", "macos-aarch64"}
        candidates = [
            ("macos-amd64", self.sources, "incorrect", "0" * 128),
            ("macos-aarch64", self.sources, "matching", digest),
            ("macos-aarch64", self.sources, "duplicate", digest),
        ]
        with tempfile.TemporaryDirectory() as directory, patch.object(
            reuse, "release_file", side_effect=download
        ) as fetch:
            reuse.collect(self.sources, missing, candidates, Path(directory))
            self.assertEqual(missing, {"macos-amd64"})
            self.assertEqual(fetch.call_count, 2)
            self.assertEqual([p.name for p in Path(directory).iterdir()], ["firefox-macos-aarch64.dmg"])

    def test_untrusted_and_failed_jobs_are_excluded(self):
        run = {"id": 5, "head_branch": "main", "head_repository_id": 1, "repository_id": 1}
        artifacts = [{"workflow_run": run, "name": name, "expired": False}
                     for name in ("revisions", "firefox-linux-amd64")]
        with patch.dict("os.environ", GITHUB_RUN_ID="99"), patch.object(reuse, "api") as api:
            api.return_value = [{"artifacts": artifacts}]
            run["head_branch"] = "feature"
            self.assertEqual(list(reuse.action_runs([])), [])
            run["head_branch"] = "main"
            api.side_effect = [
                [{"artifacts": artifacts}],
                {"path": ".github/workflows/firefox.yml", "event": "schedule"},
                {"jobs": [{"name": "linux-amd64", "conclusion": "failure"}]},
            ]
            with patch.object(reuse, "artifact_file") as fetch:
                fetch.return_value.read_text.return_value = "{}"
                self.assertEqual(list(reuse.action_runs([])), [])
