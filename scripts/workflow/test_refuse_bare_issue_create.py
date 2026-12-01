"""scripts/workflow/hooks/refuse_bare_issue_create.py: the PreToolUse hook that sends an agent's `gh issue create`
in this repository to `scripts/workflow/card.sh file`, which files the issue and puts its card on the board.

The hook reads the tool call as JSON on standard input, as the login guard does, and answers with a deny decision
or nothing. A repository is this one when `-R`/`--repo` names jamespdaily/the-genesis-prime, or, without the flag,
when the `origin` remote of the call's folder does (a real git folder made by the test).

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_refuse_bare_issue_create.py'
"""

import json
import subprocess
import tempfile
import unittest
from pathlib import Path

HOOK = Path(__file__).resolve().parent / "hooks" / "refuse_bare_issue_create.py"
THIS = "https://github.com/jamespdaily/the-genesis-prime.git"
OTHER = "https://github.com/someone/other-project.git"


class RefuseBareIssueCreateTest(unittest.TestCase):
    def folder(self, origin: str) -> str:
        directory = tempfile.TemporaryDirectory(prefix="genesis-issue-guard-")
        self.addCleanup(directory.cleanup)
        subprocess.run(["git", "init", "-q", directory.name], check=True)
        subprocess.run(["git", "-C", directory.name, "remote", "add", "origin", origin], check=True)
        return directory.name

    def run_hook(self, command: str, origin: str = THIS) -> dict:
        event = {"tool_name": "Bash", "tool_input": {"command": command}, "cwd": self.folder(origin)}
        done = subprocess.run(["python3.13", "-I", str(HOOK)], input=json.dumps(event), capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        return json.loads(done.stdout)["hookSpecificOutput"] if done.stdout.strip() else {}

    def test_a_bare_issue_create_in_this_repository_is_refused(self):
        rows = [
            "gh issue create --title T --body B",
            "gh issue create",
            "GH_TOKEN=$(gh auth token --user jamespdaily) gh issue create --title T --body-file f --label x",
            "cd /somewhere && gh issue create --title T",
            "git status; gh issue create -t T",
            "echo hi | gh   issue   create --title T",
            "gh issue create -R jamespdaily/the-genesis-prime --title T",
            "gh issue create --repo=jamespdaily/the-genesis-prime --title T",
        ]
        for command in rows:
            with self.subTest(command=command):
                answer = self.run_hook(command)
                self.assertEqual(answer.get("permissionDecision"), "deny")
                self.assertIn("scripts/workflow/card.sh file", answer["permissionDecisionReason"])

    def test_the_card_script_and_other_commands_pass_the_filing_guard(self):
        rows = [
            ("scripts/workflow/card.sh file --title T --body-file f --milestone M --parent 3 --status 'To do'", THIS),
            ("gh issue view 5", THIS),
            ("gh issue comment 5 --body 'x'", THIS),
            ("gh issue create -R someone/other-project --title T", THIS),
            ("gh issue create --repo someone/other-project --title T", THIS),
            ("gh issue create --title T", OTHER),
            ("grep -rn 'gh issue create' scripts/", THIS),
            ('echo "run gh issue create later"', THIS),
            ("gh pr create --title T", THIS),
        ]
        for command, origin in rows:
            with self.subTest(command=command):
                self.assertEqual(self.run_hook(command, origin), {})


if __name__ == "__main__":
    unittest.main()
