#!/usr/bin/env python3
"""Create a source archive next to the project. Exclude private signing and build files."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import sys
import subprocess
import os

root = Path(__file__).resolve().parents[1]
os.chdir(root)
subprocess.run([sys.executable, "Tests/verify.py"], check=True)
files = []
for folder in ("Assets.xcassets", "Config", "Demo", "NamiMusic.xcodeproj", "Sources", "Tools", "Tests", ".github"):
    files.extend(Path(folder).rglob("*"))
files += [Path("build.sh"), Path("README.md")]
output = root.parent / "NamiMusic-Source.zip"
with ZipFile(output, "w", compression=ZIP_DEFLATED) as archive:
    for path in sorted(files):
        if not path.is_file() or path.is_symlink() or path.name == ".DS_Store":
            continue
        if set(path.parts) & {"__pycache__", "xcuserdata", ".git", "DerivedData", ".build"}:
            continue
        if path.suffix in {".p12", ".pem", ".key", ".mobileprovision"}:
            continue
        archive.write(path, "NamiMusic/" + str(path))
with ZipFile(output) as archive:
    assert archive.testzip() is None
    print(output, len(archive.namelist()), "files")

