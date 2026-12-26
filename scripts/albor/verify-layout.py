"""Refuse to sign a changed set of native binaries until the signing order is reviewed."""
from pathlib import Path
import sys

contents = Path(sys.argv[1]) / "Contents"
sparkle = Path("Frameworks/Sparkle.framework/Versions/B")
expected = {Path("MacOS/Albor"), Path("Frameworks/libYabOriginalPanel.dylib"), sparkle / "Sparkle", sparkle / "Autoupdate",
            sparkle / "Updater.app/Contents/MacOS/Updater",
            *(sparkle / f"XPCServices/{name}.xpc/Contents/MacOS/{name}" for name in ("Installer", "Downloader"))}
magic = {bytes.fromhex(value) for value in ("feedface", "feedfacf", "cafebabe", "cafebabf")}
magic |= {value[::-1] for value in magic}
actual = set()
for file in contents.rglob("*"):
    if file.is_symlink() or not file.is_file():
        continue
    with file.open("rb") as stream:
        if stream.read(4) in magic:
            actual.add(file.relative_to(contents))
if expected != actual:
    sys.exit("Review signing order and entitlements for changed binaries: " +
             ", ".join(sorted(map(str, expected ^ actual))))
