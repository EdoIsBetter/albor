# Licensed under GPL-3.0. See LICENSE.
"""Use only synthetic products. Neither a real application nor a user profile is needed."""
from pathlib import Path
import plistlib
import runpy
import tempfile

guard = runpy.run_path(str(Path(__file__).resolve().parents[1] / "albor/check-debug.py"))
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp).resolve()
    app = root / "Build/Products/Debug/Albor.app"
    binary = app / "Contents/MacOS/Albor"
    binary.parent.mkdir(parents=True)
    binary.touch(mode=0o700)
    library = binary.with_name("Albor.debug.dylib")
    library.touch()
    info = app / "Contents/Info.plist"

    def rejected(path):
        try:
            guard["check_debug"](path)
        except SystemExit:
            return
        raise AssertionError("Unexpected product allowed")

    rejected(app)
    for identifier in ("org.alborbrowser.albor", "org.alborbrowser.albor.debug.extra", "", guard["DEBUG_ID"]):
        info.write_bytes(plistlib.dumps({"CFBundleIdentifier": identifier, "CFBundleExecutable": "Albor"}))
        if identifier == guard["DEBUG_ID"]:
            guard["check_debug"](app)
        else:
            rejected(app)
    redirected = root / "other/Products/Debug/Albor.app"
    redirected.parent.mkdir(parents=True)
    redirected.symlink_to(app)
    rejected(redirected)
    library.unlink()
    rejected(app)
    print("PASS Debug-only target checks")
