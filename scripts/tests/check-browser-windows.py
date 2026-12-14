#!/usr/bin/env python3
"""Run window lifecycle checks against a built Debug app, with isolated application data."""
import json
import os
import pathlib
import plistlib
import runpy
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
guard = runpy.run_path(str(root / "scripts/albor/check-debug.py"))
check_debug = guard["check_debug"]
source_app = products / "Albor.app"
info = check_debug(source_app)
info.update(CFBundleDisplayName="Albor Debug Check", CFBundleExecutable="WindowCheck", CFBundleName="Albor Debug Check")


def profile(folder):
    nonce = str(uuid.uuid4())
    home = folder / nonce
    (home / "Library/Application Support").mkdir(parents=True)
    (home / "state").mkdir()
    return home, {"HOME": str(home), "CFFIXED_USER_HOME": str(home), "ALBOR_TEST_NONCE": nonce}


with tempfile.TemporaryDirectory(prefix="nook-window-check-") as temporary:
    folder = pathlib.Path(temporary).resolve()
    contents = folder / "WindowCheck.app/Contents"
    binaries = contents / "MacOS"
    binaries.mkdir(parents=True)
    for part in ("Resources", "Frameworks"):
        source = products / "Albor.app/Contents" / part
        if sandbox:
            shutil.copytree(source, contents / part, symlinks=True)
        else:
            (contents / part).symlink_to(source)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    library = binaries / "Albor.debug.dylib"
    shutil.copy2(products / "Albor.app/Contents/MacOS/Albor.debug.dylib", library)
    command = [
        "swiftc", "-parse-as-library", "-I", str(products), "-I", str(products / "include"),
        "-I", str(derived / "SourcePackages/checkouts/swift-atomics/Sources/_AtomicsShims/include"),
        "-Xcc", "-fmodule-map-file=" + str(derived / "Build/Intermediates.noindex/GeneratedModuleMaps/MuteableWKWebView.modulemap"),
        "-F", str(products), "-F", str(contents / "Frameworks"),
        str(library), str(root / "scripts/tests/DebugProfile.swift"),
        "-Xlinker", "-rpath", "-Xlinker", "@executable_path",
        "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
        "-o", str(binaries / "WindowCheck"),
    ]

    def compile_check(filename):
        subprocess.run(command + [str(root / "scripts/tests" / filename)], check=True)
        subprocess.run(["codesign", "--force", "--sign", "-", str(binaries / "WindowCheck")], check=True)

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
        check_debug(contents.parent, "WindowCheck")
        subprocess.run([str(binaries / "WindowCheck"), str(external)], check=True, timeout=40)
        sys.exit(0)

    for filename in ("AlborSecurityCheck.swift", "BrowserWindowOpeningCheck.swift"):
        compile_check(filename)
        home, env = profile(folder)
        args = [str(binaries / "WindowCheck"), "-NookStateDir", str(home / "state")]
        if filename == "AlborSecurityCheck.swift":
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as local:
                local.bind(("127.0.0.1", 0))
                args.extend(["-NookDevMCPPort", str(local.getsockname()[1])])
        check_debug(contents.parent, "WindowCheck")
        subprocess.run(args, env={**os.environ, **env}, check=True, timeout=60)

    # Use the real SwiftUI App entry point and macOS URL delivery for cold launches.
    compile_check("BrowserColdLaunchCheck.swift")
    for scenario in ("routed", "tabs", "no-windows", "restored"):
        home, env = profile(folder)
        scenario_app = folder / (scenario + ".app")
        shutil.copytree(contents.parent, scenario_app, symlinks=True)
        report = folder / (scenario + ".json")
        subprocess.run(["codesign", "--force", "--sign", "-", str(scenario_app / "Contents/MacOS/WindowCheck")], check=True)
        check_debug(scenario_app, "WindowCheck")
        subprocess.run([
            "open", *[arg for key, value in env.items() for arg in ("--env", key + "=" + value)], "-W", "-n", "-a", str(scenario_app),
            "--stdout", str(folder / (scenario + ".log")), "--stderr", str(folder / (scenario + ".log")),
            "https://window-check.invalid/" + scenario, "--args",
            "-NookStateDir", str(home / "state"),
            "-NookColdCheckCase", scenario, "-NookColdCheckReport", str(report),
        ], check=True, timeout=45)
        log = (folder / (scenario + ".log")).read_text(errors="replace")
        for line in log.splitlines():
            if line.startswith("Checked test profile "):
                print(line, flush=True)
        result = json.loads(report.read_text())
        print("Cold launch:", json.dumps(result, sort_keys=True), flush=True)
        if not result["passed"]:
            print(log, flush=True)
        assert result["passed"], result
