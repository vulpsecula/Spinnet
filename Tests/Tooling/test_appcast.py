"""The update feed script/update_appcast.py writes."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

SCRIPT = Path(__file__).resolve().parents[2] / "script/update_appcast.py"
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


class AppcastTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.feed = self.root / "appcast.xml"

    def release(self, label, build, *extra, bundle_id="com.example.app"):
        archive = self.root / f"Spinnet-{label}.dmg"
        archive.write_bytes(b"12345")
        source = ["--feed", str(self.feed)] if self.feed.exists() else ["--new-feed"]
        return subprocess.run([sys.executable, str(SCRIPT), *source, "--bundle-id", bundle_id, "--label", label,
                               "--build", str(build), "--minimum-system", "13.0", "--archive", str(archive),
                               "--signature", "c2ln", "--output", str(self.feed), *extra], text=True, capture_output=True)

    def items(self):
        return ET.parse(self.feed).getroot().findall("channel/item")

    def test_the_newest_release_is_first_and_pre_releases_are_on_the_beta_channel(self):
        notes = self.root / "notes.md"
        notes.write_text("- **Faster** & <smaller>")
        for label, build, extra in [("1.0.0-beta.3", 1100, []), ("1.0.0", 1101, ["--notes", str(notes)])]:
            result = self.release(label, build, *extra)
            self.assertEqual(result.returncode, 0, result.stderr)
        stable, beta = self.items()
        self.assertEqual([item.findtext(SPARKLE + "shortVersionString") for item in (stable, beta)], ["1.0.0", "1.0.0-beta.3"])
        self.assertEqual(beta.findtext(SPARKLE + "channel"), "beta")
        self.assertIsNone(stable.find(SPARKLE + "channel"))
        self.assertEqual(stable.findtext("description"), "- **Faster** & <smaller>")
        self.assertEqual(stable.find("enclosure").attrib, {
            "url": "https://github.com/vulpsecula/Spinnet/releases/download/v1.0.0/Spinnet-1.0.0.dmg",
            "length": "5", "type": "application/octet-stream", SPARKLE + "edSignature": "c2ln"})

    def test_a_build_that_is_not_newer_or_another_apps_feed_is_refused(self):
        self.assertEqual(self.release("1.0.0", 1101).returncode, 0)
        published = self.feed.read_text()
        for label, build, bundle_id in [("1.0.1", 1101, "com.example.app"), ("1.0.1", 999, "com.example.app"),
                                        ("1.0.1", 1200, "com.example.other")]:
            with self.subTest(build=build, bundle_id=bundle_id):
                self.assertNotEqual(self.release(label, build, bundle_id=bundle_id).returncode, 0)
                self.assertEqual(self.feed.read_text(), published)


if __name__ == "__main__":
    unittest.main()
