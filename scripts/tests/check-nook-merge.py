"""Rehearse the GitHub job with local Git remotes and a fake gh. No token or network."""
import os
from pathlib import Path
import subprocess
import tempfile
import textwrap

workflow = Path(__file__).resolve().parents[2] / ".github/workflows/albor-nook-merge.yml"
job = textwrap.dedent(workflow.read_text().rsplit("        run: |\n", 1)[1])
job = job.replace("https://github.com/nook-browser/Nook.git", '"$LOCAL_SOURCE"')
assert "https://" not in job


def git(cwd, *args):
    return subprocess.run(["git", *args], cwd=cwd, env=env, capture_output=True,
                          text=True, check=True).stdout.strip()


def commit(repo, name, data):
    (repo / name).write_text(data)
    git(repo, "add", name)
    git(repo, "commit", "-qm", data)


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory).resolve()
    upstream = root / "upstream"
    env = dict(PATH=str(root) + os.pathsep + os.environ["PATH"], HOME=str(root),
               GIT_CONFIG_NOSYSTEM="1", GIT_ALLOW_PROTOCOL="file", LOCAL_SOURCE=str(upstream),
               GIT_AUTHOR_NAME="QA", GIT_AUTHOR_EMAIL="qa@example.invalid",
               GIT_COMMITTER_NAME="QA", GIT_COMMITTER_EMAIL="qa@example.invalid")
    gh = root / "gh"
    gh.write_text("""#!/bin/bash
case "$1 $2" in
  "pr list")
    case "$*" in *"--state all"*"number,state,isCrossRepository"*"CLOSED"*"MERGED"*) ;; *) exit 98 ;; esac
    case "$STATE" in
      CLOSED|MERGED) echo finished; exit 0 ;;
      LATE) if [ -f "$EVENTS.seen" ]; then echo finished; fi; touch "$EVENTS.seen"; exit 0 ;;
    esac
    if [ -f "$EVENTS" ] && [ "$MISSING" != true ]; then echo 42; else echo "$STATE"; fi
    exit 0 ;;
  "pr edit"|"pr create"|"issue create") echo "$1 $2" >> "$EVENTS"; exit "$FAIL" ;;
  *) exit 99 ;;
esac
""")
    gh.chmod(0o700)
    git(root, "init", "-b", "main", "upstream")
    commit(upstream, "base", "baseline")
    git(root, "clone", "--bare", "upstream", "albor.git")
    git(root, "clone", "albor.git", "albor")
    fork = root / "albor"
    commit(fork, "base", "local change")
    git(fork, "push", "origin", "main")
    main = git(fork, "rev-parse", "main")

    def run(name, expected="", state="", fail=0, dry=False, missing=False, rc=None):
        git(root, "clone", "albor.git", name)
        events = root / (name + ".events")
        result = subprocess.run(["/bin/bash", "-e", "-c", job], cwd=root / name,
                                env=dict(env, EVENTS=str(events), STATE=state, FAIL=str(fail),
                                         DRY_RUN=str(dry).lower(), MISSING=str(missing).lower()),
                                text=True, capture_output=True)
        assert result.returncode == (fail if rc is None else rc), (name, result.stderr, result.stdout)
        assert (events.read_text().strip() if events.exists() else "") == expected, name
        if state in ("CLOSED", "MERGED", "LATE"):
            assert "::warning::" in result.stdout, name
        assert git(fork, "ls-remote", "origin", "refs/heads/main").split()[0] == main
        print("PASS", name)

    run("current")
    commit(upstream, "update", "new code")
    run("closed", state="CLOSED")
    run("merged", state="MERGED")
    run("dry-run", dry=True)
    assert "nook-merge/" not in git(fork, "ls-remote", "--heads", "origin")
    run("interrupted", "pr create", fail=7)
    before = git(fork, "ls-remote", "--heads", "origin")
    assert "nook-merge/" + git(upstream, "rev-parse", "HEAD") in before
    run("closed-existing-branch", state="CLOSED")
    run("closed-before-create", state="LATE")
    run("retry", "pr create")
    assert before == git(fork, "ls-remote", "--heads", "origin")
    run("existing", "pr edit", state="42")
    run("existing-preview", state="42", dry=True)
    run("edit-failed", "pr edit", state="42", fail=8)
    run("no-confirmation", "pr create", missing=True, rc=1)
    run("ambiguous", state="42\n43", rc=1)
    commit(upstream, "urgent", "same day update")
    run("new-revision", "pr create")
    commit(upstream, "base", "upstream change")
    run("conflict", "issue create", rc=1)
    run("dry-conflict", dry=True, rc=1)
