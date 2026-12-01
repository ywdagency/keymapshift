#!/usr/bin/env python3
"""Prepare a signed Sparkle feed for a single stable GitHub release."""

import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET

RELEASES = "https://github.com/ywdagency/keymapshift/releases"
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
TOOLS = Path(__file__).resolve().parents[1] / ".build/artifacts/sparkle/Sparkle/bin"


def enclosure_signature(feed, image, version, build):
    channel = ET.parse(feed).getroot().find("channel")
    items = channel.findall("item") if channel is not None else []
    if len(items) != 1:
        raise ValueError("Expected one KeymapShift update in the feed.")
    item = items[0]
    if (item.findtext(SPARKLE + "version") != build
            or item.findtext(SPARKLE + "shortVersionString") != version
            or item.findtext(SPARKLE + "minimumSystemVersion") != "15.0"):
        raise ValueError("Feed metadata does not match the release.")
    enclosure = item.find("enclosure")
    if (enclosure is None or enclosure.get("length") != str(image.stat().st_size)
            or enclosure.get("url") != f"{RELEASES}/download/v{version}/{image.name}"
            or not enclosure.get(SPARKLE + "edSignature")):
        raise ValueError("Expected the signed, version-specific DMG in the feed.")
    return enclosure.attrib[SPARKLE + "edSignature"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("version")
    parser.add_argument("build")
    parser.add_argument("--previous-feed", type=Path)
    args = parser.parse_args()
    image = args.image.resolve()
    if (not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version)
            or not re.fullmatch(r"[1-9][0-9]*", args.build)
            or image.name != f"KeymapShift-{args.version}-macOS-universal.dmg"):
        parser.error("Expected a release version, build number and matching distribution DMG.")

    if args.previous_feed:
        versions = ET.parse(args.previous_feed).findall(f"./channel/item/{SPARKLE}version")
        if not versions or any(int(v.text) >= int(args.build) for v in versions):
            parser.error("Build number must exceed the current stable feed.")

    secret = os.environ.pop("SPARKLE_PRIVATE_KEY", None)
    if secret is None:
        key_args = ["--account", "keymapshift-release"]
        key_input = None
    elif secret.strip():
        key_args = ["--ed-key-file", "-"]
        key_input = secret.strip().encode()
    else:
        parser.error("SPARKLE_PRIVATE_KEY is empty.")

    with tempfile.TemporaryDirectory(dir=image.parent) as staging:
        folder = Path(staging)
        os.link(image, folder / image.name)
        feed = folder / "appcast.xml"
        subprocess.run([TOOLS / "generate_appcast", *key_args, "--maximum-deltas", "0",
                        "--download-url-prefix", f"{RELEASES}/download/v{args.version}/",
                        "-o", feed, folder], input=key_input, check=True)
        signature = enclosure_signature(feed, image, args.version, args.build)
        for files in ([feed], [image, signature]):
            subprocess.run([TOOLS / "sign_update", *key_args, "--verify", *files],
                           input=key_input, check=True)
        feed.replace(image.parent / "appcast.xml")


if __name__ == "__main__":
    main()
