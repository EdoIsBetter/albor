"""Rehearse the GitHub job with local Git remotes and a fake gh. No token or network."""
import os
from pathlib import Path
import subprocess
import tempfile
import textwrap

workflow = Path(__file__).resolve().parents[2] / ".github/workflows/albor-nook-merge.yml"
job = textwrap.dedent(workflow.read_text().split("        run: |\n", 1)[1])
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
  "pr list") echo "$STATE"; exit 0 ;;
  "pr create"|"issue create") echo "$1 $2" >> "$EVENTS"; exit "$FAIL" ;;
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

    def run(name, expected="", state="", fail=0):
        git(root, "clone", "albor.git", name)
        events = root / (name + ".events")
        result = subprocess.run(["/bin/bash", "-e", "-c", job], cwd=root / name,
                                env=dict(env, EVENTS=str(events), STATE=state, FAIL=str(fail)),
                                text=True, capture_output=True)
        assert result.returncode == fail, (name, result.stderr, result.stdout)
        assert (events.read_text().strip() if events.exists() else "") == expected, name
        assert git(fork, "ls-remote", "origin", "refs/heads/main").split()[0] == main
        print("PASS", name)

    run("current")
    commit(upstream, "update", "new code")
    run("interrupted", "pr create", fail=7)
    before = git(fork, "ls-remote", "--heads", "origin")
    assert "nook-merge/" + git(upstream, "rev-parse", "HEAD") in before
    run("retry", "pr create")
    assert before == git(fork, "ls-remote", "--heads", "origin")
    run("existing", state="OPEN")
    run("closed", state="CLOSED")
    commit(upstream, "urgent", "same day update")
    run("new-revision", "pr create")
    commit(upstream, "base", "upstream change")
    run("conflict", "issue create")
