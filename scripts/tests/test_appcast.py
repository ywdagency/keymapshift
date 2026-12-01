import importlib.util
from pathlib import Path
import tempfile
import unittest
import xml.etree.ElementTree as ET


spec = importlib.util.spec_from_file_location("appcast", Path(__file__).resolve().parents[1] / "prepare-appcast.py")
appcast = importlib.util.module_from_spec(spec)
spec.loader.exec_module(appcast)


class AppcastTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.image = Path(temp.name) / "KeymapShift-0.2.8-macOS-universal.dmg"
        self.image.write_bytes(b"test image")
        self.feed = Path(temp.name) / "appcast.xml"
        self.root = ET.Element("rss")
        item = ET.SubElement(ET.SubElement(self.root, "channel"), "item")
        for name, value in (("version", "11"), ("shortVersionString", "0.2.8"), ("minimumSystemVersion", "15.0")):
            ET.SubElement(item, appcast.SPARKLE + name).text = value
        self.enclosure = ET.SubElement(item, "enclosure", {
            "length": str(self.image.stat().st_size),
            "url": f"{appcast.RELEASES}/download/v0.2.8/{self.image.name}",
            appcast.SPARKLE + "edSignature": "test-signature",
        })

    def verify(self, build="11"):
        ET.ElementTree(self.root).write(self.feed)
        return appcast.enclosure_signature(self.feed, self.image, "0.2.8", build)

    def test_signature_belongs_to_expected_versioned_asset(self):
        self.assertEqual(self.verify(), "test-signature")
        with self.assertRaises(ValueError):
            self.verify(build="12")
        for key, value in (("url", "https://example.org/update"), ("length", "0"),
                           (appcast.SPARKLE + "edSignature", "")):
            original = self.enclosure.get(key)
            self.enclosure.set(key, value)
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.verify()
            self.enclosure.set(key, original)
