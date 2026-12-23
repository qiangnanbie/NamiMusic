#!/usr/bin/env python3
"""Check the Xcode project, catalog, sample tracks, and Swift syntax."""
from pathlib import Path
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
swift = os.environ.get("SWIFTC", "swiftc")
for platform in ("arm64-apple-ios17.0", "arm64-apple-macosx14.0"):
    subprocess.run([swift, "-frontend", "-parse", "-target", platform,
                    *sorted(Path("Sources").glob("*.swift"))], check=True)
    print("PASS · Swift parse", platform)
subprocess.run(["sh", "Tests/run.sh"], check=True)
subprocess.run(["bash", "-n", "build.sh"], check=True)
pbx = Path("NamiMusic.xcodeproj/project.pbxproj").read_text()
scheme = ET.parse("NamiMusic.xcodeproj/xcshareddata/xcschemes/NamiMusic.xcscheme")
assert all(item.get("BlueprintIdentifier", "missing") in pbx
           for item in scheme.findall(".//BuildableReference"))
for path in ("Sources", "Assets.xcassets", "Demo"):
    assert f"path = {path};" in pbx and Path(path).is_dir()
for path in ("iOS.plist", "macOS.plist", "macOS.entitlements"):
    plistlib.loads((Path("Config") / path).read_bytes())
catalog = Path("Assets.xcassets/AppIcon.appiconset")
for item in json.loads((catalog / "Contents.json").read_text())["images"]:
    size = int(float(item["size"].split("x")[0]) * int(item.get("scale", "1x")[0]))
    png = (catalog / item["filename"]).read_bytes()
    assert png[:8] == b"\x89PNG\r\n\x1a\n"
    assert struct.unpack(">II", png[16:24]) == (size, size), item
print("PASS · Xcode configuration, scheme and app icons")
demo = Path("Demo")
songs = json.loads((demo / "tracks.json").read_text())
assert len(songs) == 3 and len({s["id"] for s in songs}) == 3
for song in songs:
    for key in ("id", "title", "artist", "album", "audio", "cover", "lyrics"):
        assert isinstance(song[key], str) and song[key].strip(), key
    audio = demo / song["audio"]
    cover = demo / song["cover"]
    assert audio.stat().st_size > 50000 and cover.stat().st_size > 1024
    stamps = [int(m)*60 + float(s) for m, s in re.findall(r"\[(\d+):(\d+(?:\.\d+)?)\]", song["lyrics"])]
    assert stamps and stamps == sorted(stamps), song["title"]
    if shutil.which("ffprobe"):
        seconds = float(subprocess.check_output(["ffprobe", "-v", "error", "-show_entries",
                         "format=duration", "-of", "csv=p=0", str(audio)], text=True))
        assert seconds > stamps[-1] and seconds > 40, (song["title"], seconds)
    if shutil.which("ffmpeg"):
        for path in (audio, cover):
            subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-i", path,
                            "-f", "null", "-"], check=True)
    print("PASS ·", song["title"], len(stamps), "timed lines")

