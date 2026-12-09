"""Tests of play_service/tested_tree.sh: it asks GitHub only with the GH_TOKEN it is given.

gh's active login on Jim's Mac is a work account that must never reach this project (2026-12-09),
so a run without GH_TOKEN asks nothing and exits 2, and a run with one hands that token to every
gh call. The fake gh logs the token it was started with and answers the four questions the script
asks for a commit whose one parent passed both jobs.
"""

import os
import shutil
import stat
import subprocess
import tempfile
import unittest

SCRIPT = os.path.join(os.path.dirname(__file__), "play_service", "tested_tree.sh")

FAKE_GH = """#!/bin/sh
echo "${GH_TOKEN-unset}" >>"$FAKE_LOG"
case "$*" in
  *"/annotations"*) echo "tested tree TREE" ;;
  *"/check-runs"*) echo "1 completed:success" ;;
  *".commit.tree.sha"*) echo TREE ;;
  *".parents[].sha"*) echo PARENT ;;
  *) exit 99 ;;
esac
"""


class TestedTreeLogin(unittest.TestCase):
    def setUp(self):
        folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, folder, ignore_errors=True)
        self.log = os.path.join(folder, "gh.log")
        gh = os.path.join(folder, "gh")
        with open(gh, "w") as file:
            file.write(FAKE_GH)
        os.chmod(gh, os.stat(gh).st_mode | stat.S_IXUSR)
        self.folder = folder

    def run_script(self, **environment):
        env = {
            "PATH": f"{self.folder}:/usr/bin:/bin",
            "FAKE_LOG": self.log,
            **environment,
        }
        return subprocess.run(
            ["bash", SCRIPT, "owner/repo", "COMMIT", "check", "tools"],
            env=env,
            capture_output=True,
            text=True,
        )

    def asked(self):
        if not os.path.exists(self.log):
            return []
        with open(self.log) as file:
            return file.read().split()

    def test_without_a_token_it_exits_2_and_asks_github_nothing(self):
        for name, environment in [("not set", {}), ("empty", {"GH_TOKEN": ""})]:
            with self.subTest(name):
                ran = self.run_script(**environment)
                self.assertEqual(ran.returncode, 2, ran.stderr)
                self.assertIn("GH_TOKEN is not set", ran.stderr)
                self.assertEqual(self.asked(), [])

    def test_with_a_token_every_gh_call_carries_it(self):
        ran = self.run_script(GH_TOKEN="given-token")
        self.assertEqual(ran.returncode, 0, ran.stderr)
        self.assertEqual(ran.stdout.strip(), "PARENT")
        asked = self.asked()
        self.assertGreater(len(asked), 0)
        self.assertEqual(set(asked), {"given-token"})


if __name__ == "__main__":
    unittest.main()
