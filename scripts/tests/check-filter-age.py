"""Exercise the age gate using temporary list fixtures only."""
import json
import os
import shutil
import subprocess
import textwrap
from pathlib import Path
import runpy
import tempfile
from datetime import datetime, timedelta, timezone

check = runpy.run_path(str(Path(__file__).resolve().parents[1] / "albor/filter-age.py"))
urls = check["sources"]()
now = datetime(2026, 12, 13, tzinfo=timezone.utc)
with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    for name in urls:
        (root / name).write_bytes(b"synthetic list")
    rows = {name: dict(source=url, fetched="2026-11-29T00:00:00Z", sha256=check["checksum"](root / name))
            for name, url in urls.items()}
    verify = lambda: check["verify"](rows, urls, root, now)
    assert not verify()
    assert len(check["verify"](rows, urls, root, now + timedelta(seconds=1))) == len(urls)
    name = next(iter(urls))
    for field, value in [("source", "https://example.invalid"), ("fetched", "bad"),
                         ("fetched", "2026-12-14T00:00:00Z"), ("sha256", "bad")]:
        original = rows[name][field]
        rows[name][field] = value
        try:
            verify()
            raise AssertionError(field)
        except ValueError:
            rows[name][field] = original
    (root / name).write_bytes(b"changed")
    try:
        verify()
        raise AssertionError("altered file")
    except ValueError:
        pass
    del rows[name]
    try:
        verify()
        raise AssertionError("missing entry")
    except ValueError:
        pass
    try:
        json.loads('{"a":1,"a":2}', object_pairs_hook=check["unique"])
        raise AssertionError("duplicate key")
    except ValueError:
        pass
print("PASS boundary, clock, URL, digest, altered file and manifest validation")

# Exercise the shipped refresh, manifest and issue logic without making network calls.
repo = Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory() as d:
    p=Path(d)
    for f in ['scripts/refresh-filter-lists.sh','scripts/albor/filter-age.py']:
        (p/f).parent.mkdir(exist_ok=True,parents=True)
        shutil.copy2(repo / f,p/f)
    resources=p/'Packages/NookBlocker/Sources/NookBlocker/Resources'
    resources.mkdir(parents=True)
    (p/'curl').write_text('#!/bin/bash\nset -eu\nif [ "${FAIL:-}" = "yes" ]; then exit 6; fi\nprintf "! Test list\\n%06000d\\n" 0 > "${!#}"\n')
    (p/'node').write_text('#!/bin/bash\nexit 0\n')
    for f in [p/'curl',p/'node']: f.chmod(0o700)
    env = dict(PATH=str(p) + os.pathsep + os.environ["PATH"], HOME=str(p))
    def test(args,rc=0,**more):
        proc=subprocess.run(args,cwd=p,env=dict(env,**more),capture_output=True,text=True)
        assert proc.returncode==rc,(args,proc.stderr[:280])
    gate=['python3','-I','scripts/albor/filter-age.py']
    refresh=['bash','scripts/refresh-filter-lists.sh']
    test(gate,2)
    test(refresh)
    test(gate)
    manifest=p/'scripts/albor/filter-lists.json'
    data=json.loads(manifest.read_text())
    for item in data.values():item['fetched']='2020-01-01T00:00:00Z'
    manifest.write_text(json.dumps(data))
    test(gate,3)
    test(gate+['--allow-stale-lists'])
    job=textwrap.dedent((repo / '.github/workflows/filter-lists-check.yml').read_text().rsplit("        run: |\n",1)[1])
    (p/'gh').write_text('#!/bin/bash\ncase "$1 $2" in "issue list") echo "$ISSUE";; "issue create") touch opened;; *) exit 99;; esac\n')
    (p/'gh').chmod(0o700)
    test(['bash','-c',job],3,RUNNER_TEMP=d,ISSUE='12')
    assert not (p/'opened').exists()
    test(['bash','-c',job],3,RUNNER_TEMP=d,ISSUE='')
    assert (p/'opened').exists()
    test(refresh)
    test(gate)
    assert data!=json.loads(manifest.read_text())
    verified=manifest.read_bytes()
    test(refresh,6,FAIL="yes")
    assert verified==manifest.read_bytes()
    (resources/'easylist.txt').write_text('altered')
    test(gate+['--allow-stale-lists'],2)
    print("PASS missing, fresh, stale, override, existing issue, new issue, unchanged re-fetch, interrupted refresh and changed hash")
