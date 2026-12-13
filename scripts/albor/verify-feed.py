"""Verify the expected top Sparkle release and matching DMG offline. Does not install anything."""
import argparse
from pathlib import Path
import re
import subprocess
from xml.etree import ElementTree as XML

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path, help="Trusted Albor.app with the expected update key")
parser.add_argument("feed", type=Path)
parser.add_argument("image", type=Path)
parser.add_argument("version")
parser.add_argument("build", type=int)
args = parser.parse_args()
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def require(condition, reason):
    if not condition:
        raise SystemExit("Feed rejected. " + reason)


require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version) and args.build > 0, "Invalid release.")
require(0 < args.feed.stat().st_size <= 4 * 1024 * 1024, "Unexpected feed length.")
data = args.feed.read_bytes().decode("utf-8")
require("<!DOCTYPE" not in data, "Unexpected document type.")
root = XML.fromstring(data)
channels = root.findall("channel")
require(root.tag == "rss" and len(channels) == 1, "Expected a single channel.")
items = channels[0].findall("item")
require(items, "Empty feed.")
builds = []
for item in items:
    entries = item.findall(ns + "version")
    require(len(entries) == 1 and re.fullmatch(r"[0-9]+", entries[0].text or ""), "Missing or ambiguous build.")
    builds.append(int(entries[0].text))
require(builds[0] == args.build and all(b < args.build for b in builds[1:]), "Unexpected or repeated latest build.")
versions = items[0].findall(ns + "shortVersionString")
require(len(versions) == 1 and versions[0].text == args.version, "Wrong release version.")
notes = items[0].findall(ns + "releaseNotesLink")
require(len(notes) == 1 and notes[0].text == f"https://github.com/EdoIsBetter/albor/releases/tag/v{args.version}",
        "Unexpected release notes URL.")
enclosures = items[0].findall("enclosure")
require(len(enclosures) == 1, "Expected one image.")
entry = enclosures[0]
expected = f"https://github.com/EdoIsBetter/albor/releases/download/v{args.version}/Albor-{args.version}.dmg"
require(entry.get("url") == expected, "Unexpected release URL.")
require(entry.get("length") == str(args.image.stat().st_size), "DMG length mismatch.")
signature = entry.get(ns + "edSignature", "")
require(re.fullmatch(r"[A-Za-z0-9+/]{86}==", signature), "Invalid signature encoding.")
subprocess.run(["xcrun", "swift", str(Path(__file__).with_name("verify-update.swift")),
                str(args.app), str(args.image), signature], check=True, stdout=subprocess.DEVNULL)
print(f"Verified the Albor {args.version} ({args.build}) feed entry and Sparkle signature.")
