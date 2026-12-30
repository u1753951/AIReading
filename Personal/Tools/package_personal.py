"""Reproduce the personal project archive from reviewed files, excluding evidence and local data."""
from pathlib import Path
import argparse
import hashlib
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PATTERNS = [
    ".gitignore", "README.md", "Info.plist", "Docs/*.md", "Design/Icon.swift",
    "AIReading/**/*.swift", "AIReading/People/AuthorDirectory.json", "AIReading/PrivacyInfo.xcprivacy",
    "AIReading/Assets.xcassets/**/Contents.json", "AIReading/Assets.xcassets/**/*.png",
    "AIReadingTests/*.swift", "AIReadingUITests/*.swift", "AIReading.xcodeproj/project.pbxproj",
    "AIReading.xcodeproj/xcshareddata/xcschemes/AIReading.xcscheme",
    "Tools/Isolated.xcconfig", "Tools/local_guide.py", "Tools/People/*.py", "Tools/package_personal.py",
]

def files():
    allowed = sorted({p for pattern in PATTERNS for p in ROOT.glob(pattern)})
    for p in allowed:
        if not p.is_file() or p.is_symlink() or ROOT not in p.resolve().parents:
            raise ValueError("Review path " + str(p))
        if p.suffix != ".png" and (b"/" + b"Users/" in p.read_bytes() or b"BEGIN " + b"PRIVATE KEY" in p.read_bytes()):
            raise ValueError("Review contents of " + str(p))
        yield p.relative_to(ROOT)

def package(output):
    if ROOT in output.resolve().parents:
        raise ValueError("Choose an output outside the source tree")
    with zipfile.ZipFile(output,"x") as z:
        for path in files():
            key = zipfile.ZipInfo("AIReading/" + path.as_posix(), (2026, 12, 30, 0, 0, 0))
            key.create_system = 3
            key.extra = b""
            key.external_attr = 0o100644 << 16
            z.writestr(key,(ROOT / path).read_bytes(),compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
    with zipfile.ZipFile(output) as z:
        if z.testzip() or len(z.namelist()) != len(list(files())):
            raise ValueError("Bad archive")
        for path in files():
            assert (ROOT / path).read_bytes() == z.read("AIReading/" + path.as_posix())
    print(hashlib.sha256(output.read_bytes()).hexdigest(),output.name)

if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("output",type=Path)
    package(cli.parse_args().output)
