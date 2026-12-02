"""scripts/workflow/test_list_check.py: where it finds an issue's test list, and what it says when
there is none, tested on a planted repository with a `gh` stub that prints a planted issue.

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_test_list_check.py'
"""

import json
import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "test_list_check.py"

GLEAM = "pub fn bar_test() {\n  Nil\n}\n\npub fn goal_test() {\n  Nil\n}\n"


def check(body: str, comments: list[str]) -> subprocess.CompletedProcess:
    """Runs `--existing HEAD 7` in a repository that defines bar_test and goal_test, with issue 7 planted."""
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / "test").mkdir()
        (root / "test" / "a_test.gleam").write_text(GLEAM)
        issue = root / "issue.json"
        issue.write_text(json.dumps({"body": body, "comments": [{"body": c} for c in comments]}))
        stub = root / "bin" / "gh"
        stub.parent.mkdir()
        stub.write_text(f"#!/bin/sh\ncat {issue}\n")
        stub.chmod(stub.stat().st_mode | stat.S_IEXEC)
        git = ["git", "-C", str(root), "-c", "user.name=t", "-c", "user.email=t@t"]
        subprocess.run(git + ["init", "-q"], check=True)
        subprocess.run(git + ["add", "."], check=True)
        subprocess.run(git + ["commit", "-qm", "plant"], check=True)
        env = {**os.environ, "PATH": f"{stub.parent}:{os.environ['PATH']}"}
        return subprocess.run(
            ["python3", "-I", str(SCRIPT), "--existing", "HEAD", "7"], cwd=root, env=env, capture_output=True, text=True
        )


class TestListCheck(unittest.TestCase):
    def test_a_test_list_heading_inside_the_body_is_found(self):
        body = "## Goal\nSee `goal_test`.\n\n## Test list\n- `bar_test`\n\n## Status\nNone."
        done = check(body, ["a comment"])
        self.assertEqual(done.returncode, 1, done.stdout)
        self.assertIn("bar_test: already at", done.stdout)

    def test_only_the_body_section_counts(self):
        body = "## Goal\nSee `goal_test`.\n\n## Test list\n- `bar_test`\n\n## Status\nNone `goal_test`."
        done = check(body, [])
        self.assertNotIn("goal_test", done.stdout)

    def test_a_headed_comment_still_wins_over_the_body(self):
        done = check("## Test list\n- `goal_test`", ["**Test list**\n- `bar_test`"])
        self.assertIn("bar_test: already at", done.stdout)
        self.assertNotIn("goal_test", done.stdout)

    def test_no_list_says_how_to_write_one(self):
        done = check("## Goal\nSee `bar_test`.", [])
        self.assertEqual(done.returncode, 2)
        for phrase in ("headed `Test list`", "in a comment or the body", "backtick each new test", "write `row`"):
            self.assertIn(phrase, done.stdout)


if __name__ == "__main__":
    unittest.main()
