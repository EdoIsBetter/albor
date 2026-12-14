# Licensed under GPL-3.0. See LICENSE.
"""Check before changing a product, signing it or launching it."""
import os
from pathlib import Path
import plistlib
import sys

DEBUG_ID = "org.alborbrowser.albor.debug"


def check_debug(app, executable="Albor"):
    app = Path(app).absolute()
    if app != app.resolve() or (executable == "Albor" and app.parts[-3:] != ("Products", "Debug", "Albor.app")):
        raise SystemExit("Refusing unexpected Debug product path: " + str(app))
    contents = app / "Contents"
    info = contents / "Info.plist"
    binary = contents / "MacOS" / executable
    for path in (info, binary, contents / "MacOS/Albor.debug.dylib"):
        if path.resolve() != path or not path.is_file():
            raise SystemExit("Refusing missing or redirected Debug component: " + str(path))
    data = plistlib.loads(info.read_bytes())
    if (data.get("CFBundleIdentifier") != DEBUG_ID or data.get("CFBundleExecutable") != executable
            or not os.access(binary, os.X_OK)):
        raise SystemExit("Expected executable " + executable + " with bundle ID " + DEBUG_ID)
    print("Verified", DEBUG_ID, binary, flush=True)
    return data


if __name__ == "__main__":
    check_debug(sys.argv[1])
