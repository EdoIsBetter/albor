"""Offline release policy checks. No real Keychain, signing, upload or GitHub calls."""
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile

source = Path(__file__).resolve().parents[1] / "albor"
with tempfile.TemporaryDirectory(prefix="albor-release-check-") as directory:
    root = Path(directory)
    tools = root / "scripts/albor"
    tools.mkdir(parents=True)
    for name in ("sign", "release", "package", "verify-dmg", "notarize", "verify-entitlements.py",
                 "verify-layout.py", "Release.entitlements"):
        shutil.copy2(source / name, tools)
    log = root / "events"
    mock = root / "bin"
    mock.mkdir()
    env = dict(PATH=f"{mock}:/usr/bin:/bin:/usr/sbin:/sbin", HOME=directory, EVENTS=str(log),
               ALBOR_SIGNING_MODE="developer-id")
    # Never inherit real developer credentials or let a command contact Apple.
    for name in ("security", "codesign", "xcrun", "spctl", "syspolicy_check", "git", "gh",
                 "ditto", "hdiutil", "xcodebuild"):
        f = mock / name
        f.write_text(r"""#!/bin/sh
echo "${0##*/} $*" >> "$EVENTS"
case "${0##*/} $1 $2" in
  "security find-identity -v")
    echo '  1) AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA "Developer ID Application: Test (TEAM123456)"' ;;
  "xcrun notarytool submit")
    if [ "$RESULT" = TIMEOUT ]; then exit 9; fi
    printf '{"status":"%s"}\n' "$RESULT" ;;
  "xcrun stapler staple"|"xcrun stapler validate")
    if [ "$RESULT" = Accepted ] && [ "$FAIL_STAGE" = "$2" ]; then exit 10; fi ;;
  "spctl -a -vvv")
    if [ "$FAIL_STAGE" = gatekeeper ]; then exit 12; fi ;;
  "syspolicy_check distribution "*)
    if [ "$FAIL_STAGE" = assessment ]; then exit 11; fi ;;
  "ditto -c -k") exit 0 ;;
  "codesign --display --entitlements") cat "$TEST_PLIST" ;;
  *) exit 88 ;;
esac
""")
        f.chmod(0o700)

    def check(label, args, success=False, **variables):
        log.write_text("")
        r = subprocess.run(args, cwd=root, env={**env, **variables}, text=True, capture_output=True)
        assert (r.returncode == 0) == success, (label, r.stdout, r.stderr)
        events = log.read_text()
        assert "git " not in events and "gh " not in events and "xcodebuild " not in events, events
        print("PASS", label)
        return events

    valid = dict(ALBOR_DEVELOPER_ID="A" * 40, ALBOR_TEAM_ID="TEAM123456")
    assert not check("production refuses missing credentials", [tools / "release", "--prepare"])
    check("team mismatch", [tools / "sign", "--check-release"],
          ALBOR_DEVELOPER_ID="A" * 40, ALBOR_TEAM_ID="OTHER12345")
    check("matching identity and team", [tools / "sign", "--check-release"], True, **valid)
    check("no notary profile", [tools / "notarize", "--preflight"], **valid)
    check("unknown mode", [tools / "sign", "--check-release"], ALBOR_SIGNING_MODE="unsupported")
    app = root / "Albor.app"
    (app / "Contents/MacOS").mkdir(parents=True)
    (app / "Contents/MacOS/Albor.debug.dylib").touch()
    assert not check("debug payload rejected", [tools / "sign", "--verify-release", app], **valid)

    layout = ["python3", "-I", tools / "verify-layout.py", app]
    framework = app / "Contents/Frameworks/Sparkle.framework/Versions/B"
    for binary in [app / "Contents/MacOS/Albor", app / "Contents/Frameworks/libYabOriginalPanel.dylib", framework / "Sparkle", framework / "Autoupdate",
                   framework / "Updater.app/Contents/MacOS/Updater",
                   *(framework / f"XPCServices/{n}.xpc/Contents/MacOS/{n}" for n in ("Downloader", "Installer"))]:
        binary.parent.mkdir(parents=True, exist_ok=True)
        binary.write_bytes(bytes.fromhex("cffaedfe"))
    check("known native layout", layout, True)
    (framework / "new-helper").write_bytes(bytes.fromhex("cafebabe"))
    check("unreviewed nested helper rejected", layout)

    plist = root / "test.plist"
    policy = ["python3", tools / "verify-entitlements.py", "developer-id", app, "Sparkle"]
    plist.write_bytes(plistlib.dumps({"com.apple.security.get-task-allow": True}))
    check("debug entitlement rejected", policy, TEST_PLIST=str(plist))
    plist.write_bytes(plistlib.dumps({"com.apple.security.cs.disable-library-validation": True}))
    check("library validation exception rejected", policy, TEST_PLIST=str(plist))

    # From here, isolate the notarization state machine from signature verification.
    (tools / "sign").write_text('#!/bin/sh\necho "sign $*" >> "$EVENTS"\n')
    for target in ("fixture.dmg", "fixture.app"):
        for result in ("Invalid", "In Progress", "TIMEOUT", "Accepted"):
            events = check(f"{target} {result}", [tools / "notarize", target], result == "Accepted",
                           RESULT=result, ALBOR_NOTARY_PROFILE="fixture", **valid)
            assert "notarytool submit" in events and "--wait" in events
            if result == "Accepted":
                end = "spctl -a -vvv -t " + ("open --context context:primary-signature " if target.endswith(".dmg") else "exec ") + target
                if target.endswith(".app"):
                    assert events.index("stapler validate") < events.index("syspolicy_check distribution") < events.index(end)
                assert events.index("stapler staple") < events.index("stapler validate") < events.index(end)
            else:
                assert "stapler" not in events
        for stage in ["staple", "validate", "gatekeeper"] + (["assessment"] if target.endswith(".app") else []):
            check(f"{target} failure at {stage}", [tools / "notarize", target],
                  RESULT="Accepted", FAIL_STAGE=stage, ALBOR_NOTARY_PROFILE="fixture", **valid)

    # Exercise the actual preparation boundary with offline stand-ins for external work.
    # Only Git reads are implemented. Any publication attempt fails this test.
    def stub(file, body):
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text('#!/bin/sh\nset -eu\necho "${0##*/} $*" >> "$EVENTS"\n' + body + '\n')
        file.chmod(0o700)

    project = root / "Nook.xcodeproj/project.pbxproj"
    project.parent.mkdir()
    original = "MARKETING_VERSION = 0.4.17;\nCURRENT_PROJECT_VERSION = 23;\n"
    project.write_text(original)
    candidate = root / "build/release-dd/Build/Products/Release/Albor.app/Contents"
    candidate.mkdir(parents=True)
    (candidate / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": "org.alborbrowser.albor",
        "CFBundleVersion": "24", "CFBundleShortVersionString": "0.4.18"}))
    stub(mock / "git", '''case "$*" in
      "rev-parse HEAD") echo current ;;
      "branch --show-current") echo albor ;;
      "status --porcelain") exit 0 ;;
      "rev-parse -q --verify refs/tags/v0.4.18") exit 1 ;;
      *) exit 88 ;;
    esac''')
    stub(mock / "python3", """test "$1" = -I
    if [ "$2" = "scripts/albor/filter-age.py" ] && [ -n "${STALE:-}" ] && [ "${3:-}" != --allow-stale-lists ]; then exit 3; fi
    if [ "$2" = "scripts/tests/${FAIL_CHECK:-}" ]; then exit 31; fi""")
    stub(mock / "xcodebuild", 'exit 0')
    stub(tools / "notarize", 'test "$1" = --preflight')
    stub(tools / "package", 'echo "$ALBOR_SIGNING_MODE" >> "$EVENTS"; echo sample > "$2"')
    stub(root / "build/release-dd/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update", 'echo fixture')
    stub(mock / "xcrun", 'test "$1" = swift; echo verified')
    lockfile = project.parent / "project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
    lockfile.parent.mkdir(parents=True)
    r = subprocess.run([tools / "release", "--security-checks"], env=env, cwd=root,
                       capture_output=True, text=True)
    assert r.returncode != 0 and "Missing SwiftPM lockfile" in r.stderr
    lockfile.write_text("{}")
    for args in (["--security-checks"], ["--prepare"], ["--prepare", "--legacy"]):
        log.write_text("")
        r = subprocess.run([tools / "release", *args], env={**env, "STALE": "1"}, cwd=root,
                           capture_output=True, text=True)
        assert r.returncode != 0 and "filter-age.py" in log.read_text() and "xcodebuild" not in log.read_text()
        r = subprocess.run([tools / "release", *args, "--allow-stale-lists"], env={**env, "STALE": "1"},
                           cwd=root, capture_output=True, text=True)
        assert r.returncode == 0 and "WARNING:" in r.stderr and "filter-age.py --allow-stale-lists" in log.read_text()
    print("PASS release and checks-only block stale lists unless explicitly overridden")
    log.write_text("")
    subprocess.run([tools / "release", "--security-checks"], env=env, cwd=root, check=True)
    events = log.read_text()
    assert "check-browser-windows.py build/security-dd" in events
    assert all(value not in events for value in ("sign ", "notarize ", "git ", "gh ", "-configuration Release"))
    print("PASS isolated security checks require locked dependencies and no signing credentials")
    for options, mode in [([], "developer-id"), (["--legacy"], "legacy")]:
        for failed in ("check-albor-release.py", "check-nook-merge.py", "check-browser-windows.py"):
            log.write_text("")
            r = subprocess.run([tools / "release", *options], env={**env, "FAIL_CHECK": failed},
                               cwd=root, capture_output=True, text=True)
            events = log.read_text()
            assert r.returncode != 0 and failed in events, (r.stderr, events)
            assert all(value not in events for value in ("-configuration Release", "package ", "sign_update ", "gh ", "git push"))
            print("PASS", mode, "stops on failure of", failed)
        log.write_text("")
        r = subprocess.run([tools / "release", "--prepare", *options], env=env, cwd=root,
                           capture_output=True, text=True)
        events = log.read_text()
        assert r.returncode == 0 and "Verified " in r.stdout, (r.stderr, events)
        assert ("notarize --preflight" in events) == (mode == "developer-id")
        assert events.index("-configuration Debug") < events.index("check-browser-windows.py") < events.index("-configuration Release")
        assert events.count("-onlyUsePackageVersionsFromResolvedFile") == 2
        assert mode in events.splitlines() and "sign_update -p" in events
        assert project.read_text() == original and "gh " not in events
        assert all("git " + verb not in events for verb in ("commit", "push", "tag"))
        print("PASS", mode, "preparation stops before publication")
