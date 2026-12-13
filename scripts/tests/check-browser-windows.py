#!/usr/bin/env python3
"""Run window lifecycle checks against a built Debug app, with isolated application data."""
import json
import pathlib
import plistlib
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import uuid

root = pathlib.Path(__file__).resolve().parents[2]
derived = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else root / "build/dd").resolve()
products = derived / "Build/Products/Debug"
sandbox = sys.argv[2:] == ["--sandbox"]
bundle_id = "com.nook.window-check." + uuid.uuid4().hex


def cleanup_application(identifier):
    if not re.fullmatch(r"com\.nook\.window-check\.[0-9a-f]{32}(?:\.[a-z-]+)?", identifier):
        raise ValueError("Unexpected test identifier")
    for parent in ("Application Support", "Caches", "WebKit", "HTTPStorages"):
        shutil.rmtree(pathlib.Path.home() / "Library" / parent / identifier, ignore_errors=True)
    shutil.rmtree(pathlib.Path.home() / "Library/Saved Application State" / (identifier + ".savedState"), ignore_errors=True)
    subprocess.run(["defaults", "delete", identifier], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


with tempfile.TemporaryDirectory(prefix="nook-window-check-") as temporary:
    folder = pathlib.Path(temporary)
    contents = folder / "WindowCheck.app/Contents"
    binaries = contents / "MacOS"
    binaries.mkdir(parents=True)
    for part in ("Resources", "Frameworks"):
        source = products / "Albor.app/Contents" / part
        if sandbox:
            shutil.copytree(source, contents / part, symlinks=True)
        else:
            (contents / part).symlink_to(source)
    with (contents / "Info.plist").open("wb") as stream:
        plistlib.dump({"CFBundleIdentifier": bundle_id, "CFBundleExecutable": "WindowCheck",
                      "CFBundlePackageType": "APPL", "CFBundleName": "Albor Debug Check"}, stream)
    library = binaries / "Albor.debug.dylib"
    shutil.copy2(products / "Albor.app/Contents/MacOS/Albor.debug.dylib", library)
    command = [
        "swiftc", "-parse-as-library", "-I", str(products), "-I", str(products / "include"),
        "-I", str(derived / "SourcePackages/checkouts/swift-atomics/Sources/_AtomicsShims/include"),
        "-Xcc", "-fmodule-map-file=" + str(derived / "Build/Intermediates.noindex/GeneratedModuleMaps/MuteableWKWebView.modulemap"),
        "-F", str(products), "-F", str(contents / "Frameworks"),
        str(library),
        "-Xlinker", "-rpath", "-Xlinker", "@executable_path",
        "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
        "-o", str(binaries / "WindowCheck"),
    ]

    def compile_check(filename):
        subprocess.run(command + [str(root / "scripts/tests" / filename)], check=True)
        subprocess.run(["codesign", "--force", "--sign", "-", str(binaries / "WindowCheck")], check=True)

    try:
        subprocess.run(["codesign", "--force", "--sign", "-", str(library)], check=True)
        if sandbox:
            # Sign only the temporary test app and use a harmless fixture outside its container.
            compile_check("SandboxCheck.swift")
            policy = folder / "Sandbox.entitlements"
            policy.write_bytes(plistlib.dumps({
                "com.apple.security.app-sandbox": True,
                "com.apple.security.network.client": True,
                "com.apple.security.files.user-selected.read-write": True,
            }))
            subprocess.run(["codesign", "--force", "--sign", "-", "--entitlements", str(policy),
                            str(contents.parent)], check=True)
            external = folder / "external.txt"
            external.write_text("test data")
            subprocess.run([str(binaries / "WindowCheck"), str(external)], check=True, timeout=40)
            sys.exit(0)

        for filename in ("AlborSecurityCheck.swift", "BrowserWindowOpeningCheck.swift"):
            compile_check(filename)
            args = [str(binaries / "WindowCheck"), "-NookStateDir", str(folder / filename[:-6])]
            if filename == "AlborSecurityCheck.swift":
                with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as local:
                    local.bind(("127.0.0.1", 0))
                    args.extend(["-NookDevMCPPort", str(local.getsockname()[1])])
            subprocess.run(args, check=True, timeout=60)
            cleanup_application(bundle_id)

        # Use the real SwiftUI App entry point and macOS URL delivery for cold launches.
        compile_check("BrowserColdLaunchCheck.swift")
        with (products / "Albor.app/Contents/Info.plist").open("rb") as stream:
            info = plistlib.load(stream)
        info.update(CFBundleDisplayName="Albor Debug Check", CFBundleIdentifier=bundle_id, CFBundleExecutable="WindowCheck", CFBundleName="Albor Debug Check")
        with (contents / "Info.plist").open("wb") as stream:
            plistlib.dump(info, stream)

        for scenario in ("routed", "tabs", "no-windows", "restored"):
            # AppKit/SwiftUI restoration is keyed by bundle identity, not NookStateDir.
            scenario_id = bundle_id + "." + scenario
            scenario_app = folder / (scenario + ".app")
            shutil.copytree(contents.parent, scenario_app, symlinks=True)
            info["CFBundleIdentifier"] = scenario_id
            with (scenario_app / "Contents/Info.plist").open("wb") as stream:
                plistlib.dump(info, stream)
            report = folder / (scenario + ".json")
            try:
                subprocess.run(["codesign", "--force", "--sign", "-", str(scenario_app / "Contents/MacOS/WindowCheck")], check=True)
                subprocess.run([
                    "open", "-W", "-n", "-a", str(scenario_app),
                    "--stdout", str(folder / (scenario + ".log")), "--stderr", str(folder / (scenario + ".log")),
                    "https://window-check.invalid/" + scenario, "--args",
                    "-NookStateDir", str(folder / scenario),
                    "-NookColdCheckCase", scenario, "-NookColdCheckReport", str(report),
                ], check=True, timeout=45)
                result = json.loads(report.read_text())
                print("Cold launch:", json.dumps(result, sort_keys=True), flush=True)
                if not result["passed"]:
                    print((folder / (scenario + ".log")).read_text(), flush=True)
                assert result["passed"], result
            finally:
                # A timeout kills `open`, not the app it launched. Stop only this disposable app.
                executable_pattern = "^" + re.escape(str(scenario_app / "Contents/MacOS/WindowCheck")) + "( |$)"
                subprocess.run(["pkill", "-f", executable_pattern], check=False)
                cleanup_application(scenario_id)
    finally:
        cleanup_application(bundle_id)
