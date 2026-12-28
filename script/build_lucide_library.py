#!/usr/bin/env python3
"""Build the Lucide library the icon panel offers.

    python3 script/build_lucide_library.py                 # downloads the pinned release
    python3 script/build_lucide_library.py --source DIR    # a checkout of lucide-icons/lucide
    python3 script/build_lucide_library.py --check --source DIR

Writes Sources/SpinnetHost/Resources/LucideIcons.deflate: raw DEFLATE over
UTF-8 lines "name TAB group TAB search words TAB path|path…", one per icon,
in the order the panel shows them, after a newline so that a lookup can search
for "\\nname\\t". LucideLibrary.swift reads it.
"""
import argparse
import hashlib
import io
import json
import pathlib
import re
import sys
import tarfile
import tempfile
import urllib.request
import xml.etree.ElementTree as ElementTree
import zlib

VERSION = "1.96.0"
SHA256 = "23199e77a21c7cd671ffc082df1cd3e09d39464c3185512d37ff26dc62c4cfd4"
URL = f"https://codeload.github.com/lucide-icons/lucide/tar.gz/refs/tags/{VERSION}"
OUTPUT = pathlib.Path(__file__).resolve().parent.parent / "Sources/SpinnetHost/Resources/LucideIcons.deflate"

# MenuItemIconGroup's raw values, in its order.
GROUPS = ["files", "text", "media", "communication", "web", "development",
          "devices", "time", "people", "shapes", "objects"]

# The first rule that fits decides. A rule is a pattern for the name or a set
# of Lucide's own categories.
RULES = [
    ("shapes", re.compile(r"^(arrow|chevron|move|corner|circle-(arrow|chevron)|square-(arrow|chevron|dashed)|align-|panel|layout|"
                          r"(circle|square|triangle|hexagon|octagon|pentagon|diamond|squircle|cone|cylinder|pyramid|torus)(-|$)(?!.*(user|code|play|pause|"
                          r"stop|music|pen|text|letter|alert|check|help|parking|power|terminal|function|library|activity|scissors|percent|gauge)))")),
    ("web", re.compile(r"^(globe|link|unlink|share|rss|wifi|cloud(-((up|down)load|backup|sync|check|off|alert|cog))?$|"
                       r"(up|down)load|cookie|qr-code|earth|external|radio-tower|router|ethernet|at-sign|satellite)")),
    ("files", re.compile(r"^(file|folder|archive|clipboard|book|notebook|library|inbox|trash|save|paperclip|sticky-note|notepad)")),
    ("time", re.compile(r"^(clock|alarm|calendar|timer|hourglass|watch|history|cloud|sun|moon|snow|thermometer|umbrella|wind|rainbow)")),
    ("devices", re.compile(r"^(battery|mouse(-(left|right|off))?$|keyboard|monitor|laptop|smartphone|tablet|printer|cpu|gpu|"
                           r"headphones|headset|speaker|hard-drive|usb|plug|bluetooth|gamepad)")),
    ("development", re.compile(r"^(database|server|git-|code|terminal|braces|brackets|bug|binary|webhook|regex|variable|workflow|"
                               r"square-(code|terminal|function)|test-tube|puzzle|package)")),
    ("people", re.compile(r"^(user|map|navigation|circle-user|square-user|contact|baby|person)")),
    ("communication", re.compile(r"^(message|mail|phone|bell|send|megaphone|voicemail|speech|quote)")),
    ("text", re.compile(r"^(letter|(circle|square)-letter|a-|type|text|pilcrow|heading|list|(square-)?pen(cil)?(-|$)|highlighter|languages)")),
    ("media", re.compile(r"^(music|play|pause|skip|volume|mic|video|camera|image|film|disc|audio|repeat|shuffle|palette)")),
    ("time", {"time", "weather", "seasons"}),
    ("communication", {"communication", "mail", "notifications", "emoji", "social"}),
    ("text", {"text"}),
    ("media", {"multimedia", "photography"}),
    ("devices", {"devices", "connectivity"}),
    ("development", {"development"}),
    ("files", {"files"}),
    ("people", {"people", "account", "buildings", "travel", "transportation", "navigation", "home"}),
    ("shapes", {"arrows", "shapes", "layout", "cursors", "math", "charts", "design"}),
    ("files", re.compile(r"^(tag|scroll-text|square-library|receipt-text)")),
    ("text", re.compile(r"^(undo|redo|replace|columns|rows|table-(?!tennis)|spell|margin|copy|lasso)")),
    ("media", re.compile(r"^(eye|captions|picture|camcorder|cctv|radio-|tv-|paint(-gun|brush)|wand|guitar|orbit|lens)")),
    ("communication", re.compile(r"^(reply|megaphone|siren|bot-message)")),
    ("web", re.compile(r"^(search|signal|screen-share|cookie|barcode)")),
    ("development", re.compile(r"^(bot|shield|funnel|robot|git|inspection)")),
    ("devices", re.compile(r"^(lamp|flashlight|touchpad|webcam|power|settings|lightbulb|zap|mouse-pointer|pointer|laser|app-window)")),
    ("people", re.compile(r"^(bed|bus|car-|ship|truck|house|building|id-card|signpost|route|locate|door|flag|brain|briefcase|glasses|ear(-|$)|mouth)")),
    ("shapes", re.compile(r"^(star|chart|layers|grip|equal|check|x-|rotate|refresh|trending|circle|square|grid|weight-tilde)")),
]

# Belong to this group whatever the rules say and are shown first in it, in
# this order; the rest follow by name.
FEATURED = {
    "files": "folder folder-open file file-text files archive inbox trash clipboard notebook book-open library paperclip save bookmark tag",
    "text": "type text-align-start text-cursor pencil highlighter languages list list-checks quote italic heading-1",
    "media": "eighth-notes play pause mic camera image film headphones palette sparkles volume-2 video disc-3",
    "communication": "mail message-circle message-square phone send bell megaphone face-slightly-smiling thumbs-up",
    "web": "globe link share-2 download upload cloud wifi rss external-link qr-code search",
    "development": "terminal code braces bug git-branch database server package puzzle workflow bot blocks",
    "devices": "monitor laptop smartphone tablet keyboard mouse printer cpu battery hard-drive plug bluetooth settings lightbulb zap",
    "time": "clock alarm-clock timer calendar hourglass watch rotate-ccw-clock sun moon cloud-rain snowflake umbrella",
    "people": "user users contact map-pin map navigation compass building car plane train-front person-cycling house flag",
    "shapes": "circle square triangle hexagon diamond arrow-right arrow-left arrow-up arrow-down layout-grid panel-left maximize star heart target chart-column",
    "objects": "gift key lock wrench hammer rocket crown trophy leaf coffee shopping-cart credit-card",
}


def group(name, categories):
    for key, names in FEATURED.items():
        if name in names.split():
            return key
    for key, rule in RULES:
        if rule & categories if isinstance(rule, set) else rule.search(name):
            return key
    return "objects"


def number(value):
    return f"{value:.3f}".rstrip("0").rstrip(".") or "0"


def path(tag, a):
    def f(key, default=0.0):
        return float(a.get(key, default))
    n = number
    if tag == "path":
        return re.sub(r"\s+", " ", a["d"].strip())
    if tag == "line":
        return f"M{n(f('x1'))} {n(f('y1'))}L{n(f('x2'))} {n(f('y2'))}"
    if tag in ("polyline", "polygon"):
        points = re.findall(r"-?[\d.]+", a["points"])
        pairs = [f"{points[i]} {points[i + 1]}" for i in range(0, len(points), 2)]
        return "M" + "L".join(pairs) + ("Z" if tag == "polygon" else "")
    if tag in ("circle", "ellipse"):
        rx, ry = (f("r"), f("r")) if tag == "circle" else (f("rx"), f("ry"))
        return (f"M{n(f('cx') - rx)} {n(f('cy'))}a{n(rx)} {n(ry)} 0 1 0 {n(2 * rx)} 0"
                f"a{n(rx)} {n(ry)} 0 1 0 {n(-2 * rx)} 0Z")
    if tag == "rect":
        x, y, w, h = f("x"), f("y"), f("width"), f("height")
        rx = f("rx", a.get("ry", 0))
        ry = f("ry", rx)
        rx, ry = min(rx, w / 2), min(ry, h / 2)
        if not rx:
            return f"M{n(x)} {n(y)}h{n(w)}v{n(h)}h{n(-w)}Z"
        arc = f"a{n(rx)} {n(ry)} 0 0 1 "
        return (f"M{n(x + rx)} {n(y)}h{n(w - 2 * rx)}{arc}{n(rx)} {n(ry)}v{n(h - 2 * ry)}{arc}{n(-rx)} {n(ry)}"
                f"h{n(2 * rx - w)}{arc}{n(-rx)} {n(-ry)}v{n(2 * ry - h)}{arc}{n(rx)} {n(-ry)}Z")
    raise SystemExit(f"error: no path for <{tag}>")


def library(icons):
    lines = []
    for svg in sorted(icons.glob("*.svg")):
        name = svg.stem
        meta = json.loads(svg.with_suffix(".json").read_text(encoding="utf-8"))
        shapes = [path(e.tag.split("}")[-1], e.attrib) for e in ElementTree.parse(svg).getroot()]
        words = [w.lower() for w in meta.get("tags", []) + meta.get("categories", [])]
        words += [alias if isinstance(alias, str) else alias["name"] for alias in meta.get("aliases", [])]
        words = ",".join(dict.fromkeys(w for w in words if w != name))
        line = [name, group(name, set(meta.get("categories", []))), words, "|".join(shapes)]
        if any(c in field for field in line for c in "\t\n") or any("|" in shape for shape in shapes):
            raise SystemExit(f"error: {name} holds a separator")
        lines.append(line)
    first = {key: names.split() for key, names in FEATURED.items()}

    def order(line):
        featured = first[line[1]]
        return GROUPS.index(line[1]), featured.index(line[0]) if line[0] in featured else len(featured), line[0]

    missing = {n for names in first.values() for n in names} - {line[0] for line in lines}
    if missing:
        raise SystemExit(f"error: this release has no {', '.join(sorted(missing))}")
    lines.sort(key=order)
    return ("\n" + "\n".join("\t".join(line) for line in lines) + "\n").encode()


def download(directory):
    data = urllib.request.urlopen(URL, timeout=60).read()
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise SystemExit(f"error: {URL} is not the archive this script was written for")
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        for member in archive:
            parts = pathlib.PurePosixPath(member.name).parts
            if member.isfile() and len(parts) == 3 and parts[1] == "icons":
                (directory / parts[2]).write_bytes(archive.extractfile(member).read())
    return directory


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--source", type=pathlib.Path)
    parser.add_argument("--check", action="store_true", help="compare the committed library instead of writing it")
    options = parser.parse_args()
    with tempfile.TemporaryDirectory() as temporary:
        icons = options.source / "icons" if options.source else download(pathlib.Path(temporary))
        text = library(icons)
    count = text.count(b"\n") - 1
    if options.check:
        if zlib.decompress(OUTPUT.read_bytes(), -15) != text:
            sys.exit("error: LucideIcons.deflate differs; run script/build_lucide_library.py")
        return print(f"{count} icons, up to date")
    packer = zlib.compressobj(9, zlib.DEFLATED, -15, 9)
    packed = packer.compress(text) + packer.flush()
    OUTPUT.write_bytes(packed)
    print(f"{count} icons, {len(text)} bytes, {len(packed)} packed")


if __name__ == "__main__":
    main()
