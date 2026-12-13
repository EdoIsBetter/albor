"""Check the entitlements actually sealed into each Albor release component."""
import pathlib
import plistlib
import subprocess
import sys

mode, app, framework, *helpers = sys.argv[1:]
expected = plistlib.loads(pathlib.Path(__file__).with_name("Release.entitlements").read_bytes())
for part in (app, framework, *helpers):
    raw = subprocess.check_output(["codesign", "--display", "--entitlements", "-", "--xml", part],
                                  stderr=subprocess.DEVNULL)
    actual = plistlib.loads(raw) if raw else {}
    if part == app and mode == "developer-id":
        if actual != expected:
            sys.exit("Main application entitlements differ from the release policy.")
    elif part.endswith("/Downloader.xpc"):
        # Sparkle's sandboxed Downloader variant may request outgoing connections.
        if set(actual) - {"com.apple.security.app-sandbox", "com.apple.security.network.client"}:
            sys.exit("Unexpected Sparkle downloader entitlements.")
    elif actual:
        sys.exit(f"Unexpected entitlements on {part}.")
    if any(key.startswith("com.apple.security.cs.") or key == "com.apple.security.get-task-allow"
           for key in actual):
        sys.exit(f"Debugging or runtime exceptions are forbidden on {part}.")
