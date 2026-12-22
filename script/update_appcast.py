#!/usr/bin/env python3
"""Adds one release to Spinnet's update feed (package_release.sh).

Reads the published feed, or starts one with --new-feed, and writes it back
unsigned with the release first. A build that is not newer than every build
already in the feed is refused: Sparkle would never offer it.
"""
import argparse
from datetime import datetime, timezone
from email.utils import format_datetime
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
REPOSITORY = "https://github.com/vulpsecula/Spinnet"
ET.register_namespace("sparkle", SPARKLE)


def tag(name):
    return f"{{{SPARKLE}}}{name}"


def new_feed(bundle_id):
    rss = ET.Element("rss", version="2.0")
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Spinnet"
    ET.SubElement(channel, tag("bundleIdentifier")).text = bundle_id
    return rss


def add_release(rss, *, bundle_id, label, build, minimum_system, archive, length, signature, notes, now):
    channel = rss.find("channel")
    if channel is None or channel.findtext(tag("bundleIdentifier")) != bundle_id:
        raise ValueError(f"the published feed is not {bundle_id}'s")
    for item in channel.findall("item"):
        if int(item.findtext(tag("version"))) >= build:
            raise ValueError(f"build {build} is not newer than {item.findtext(tag('shortVersionString'))}, "
                             f"build {item.findtext(tag('version'))}, already in the feed")
    item = ET.Element("item")
    ET.SubElement(item, "title").text = f"Spinnet {label}"
    ET.SubElement(item, "link").text = f"{REPOSITORY}/releases/tag/v{label}"
    ET.SubElement(item, "pubDate").text = format_datetime(now)
    ET.SubElement(item, tag("version")).text = str(build)
    ET.SubElement(item, tag("shortVersionString")).text = label
    ET.SubElement(item, tag("minimumSystemVersion")).text = minimum_system
    # A pre-release is offered only to people already running one.
    if "-" in label:
        ET.SubElement(item, tag("channel")).text = "beta"
    if notes:
        ET.SubElement(item, "description", {tag("format"): "markdown"}).text = notes
    ET.SubElement(item, "enclosure", {
        "url": f"{REPOSITORY}/releases/download/v{label}/{archive}",
        "length": str(length), "type": "application/octet-stream", tag("edSignature"): signature,
    })
    first = next((index for index, child in enumerate(channel) if child.tag == "item"), len(channel))
    channel.insert(first, item)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--feed", type=Path, help="the published feed")
    source.add_argument("--new-feed", action="store_true")
    for name in ["bundle-id", "label", "minimum-system", "signature"]:
        parser.add_argument("--" + name, required=True)
    parser.add_argument("--build", type=int, required=True)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--notes", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    options = parser.parse_args()
    try:
        rss = new_feed(options.bundle_id) if options.new_feed else ET.parse(options.feed).getroot()
        add_release(rss, bundle_id=options.bundle_id, label=options.label, build=options.build,
                    minimum_system=options.minimum_system, archive=options.archive.name,
                    length=options.archive.stat().st_size, signature=options.signature,
                    notes=options.notes.read_text() if options.notes else None, now=datetime.now(timezone.utc))
    except (ET.ParseError, ValueError) as error:
        sys.exit(f"error: {error}")
    ET.indent(rss)
    ET.ElementTree(rss).write(options.output, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    main()
