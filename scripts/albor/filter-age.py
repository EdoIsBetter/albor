"""Write a manifest after a manual refresh or verify all bundled remote lists offline."""
import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
RESOURCES = ROOT / "Packages/NookBlocker/Sources/NookBlocker/Resources"
MANIFEST = ROOT / "scripts/albor/filter-lists.json"
MAX_AGE = timedelta(days=14)


def sources():
    script = (ROOT / "scripts/refresh-filter-lists.sh").read_text()
    entries = re.findall(r'^\s*"([a-z0-9.-]+\.txt)\|(https://[^"]+)"', script, re.MULTILINE)
    urls = dict(entries)
    if not urls or len(entries) != len(urls):
        raise ValueError("Invalid source list")
    return urls


def checksum(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"{path.name} is missing or is not a regular file")
    return hashlib.sha256(path.read_bytes()).hexdigest()


def unique(items):
    result = dict(items)
    if len(result) != len(items):
        raise ValueError("Duplicate manifest key")
    return result


def verify(records, urls, directory, now):
    if not isinstance(records, dict) or set(records) != set(urls):
        raise ValueError("Manifest must cover every downloaded list exactly once")
    old = []
    for name, url in urls.items():
        row = records[name]
        if not isinstance(row, dict) or set(row) != {"source", "fetched", "sha256"} or row["source"] != url:
            raise ValueError(f"{name} has unexpected metadata or URL")
        if checksum(directory / name) != row["sha256"]:
            raise ValueError(f"{name} does not match the manifest SHA-256")
        stamp = datetime.strptime(row["fetched"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
        age = now - stamp
        if age < timedelta(0):
            raise ValueError(f"{name} has a future fetch time")
        if age > MAX_AGE:
            old.append(f"{name} ({age.days} days old)")
    return old


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--allow-stale-lists", action="store_true")
    mode.add_argument("--record", type=Path, help="directory of completed downloads and UTC timestamps")
    args = parser.parse_args()
    urls = sources()
    try:
        if args.record:
            d = args.record
            records = {name: {"source": url, "fetched": (d / (name + ".utc")).read_text().strip(),
                              "sha256": checksum(d / name)} for name, url in urls.items()}
            if verify(records, urls, d, datetime.now(timezone.utc)):
                raise ValueError("Refresh produced outdated downloads")
            (d / "filter-lists.json").write_text(json.dumps(records, indent=2, sort_keys=True) + "\n")
            return 0
        if MANIFEST.is_symlink():
            raise ValueError("Invalid manifest link")
        records = json.loads(MANIFEST.read_text(), object_pairs_hook=unique)
        old = verify(records, urls, RESOURCES, datetime.now(timezone.utc))
    except (OSError, ValueError, TypeError) as error:
        print(f"Invalid protection lists. {error}\nRun scripts/refresh-filter-lists.sh", file=sys.stderr)
        return 2
    if old:
        print("Bundled protection exceeds 14 days. Run scripts/refresh-filter-lists.sh", file=sys.stderr)
        print("\n".join(old), file=sys.stderr)
        if not args.allow_stale_lists:
            return 3
        print("WARNING: continuing with stale bundled protection.", file=sys.stderr)
    else:
        print(f"Verified the source, age and SHA-256 of {len(urls)} bundled lists.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
