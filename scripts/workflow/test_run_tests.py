"""scripts/workflow/run_tests and the names of the options unitest 2.0.0 removed.

A planted copy of the repository's scripts holds a planted scripts/setup/environment.sh (it records that it
was loaded) and a planted `gleam` first on the PATH (it records its working folder and arguments in
PLANT_DIR/calls and exits with the status PLANT_STATUS_OF_FILE names for the file it was given).

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_run_tests.py'
"""

import re
import shutil
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPOSITORY = HERE.parent.parent

RUNNABLE = shutil.which("sh") is not None and shutil.which("git") is not None

GLEAM_STUB = """#!/bin/sh
echo "$PWD|$*|loaded=${PLANT_ENVIRONMENT_LOADED:-no}" >>"$PLANT_DIR/calls"
for failing in $PLANT_FAILING_FILES; do
  case "$*" in *"$failing") exit 1 ;; esac
done
exit 0
"""

ENVIRONMENT_STUB = "PLANT_ENVIRONMENT_LOADED=yes\nexport PLANT_ENVIRONMENT_LOADED\n"

# The options unitest 2.0.0 removed, and the variable that named the folder a run read its tests from.
REMOVED = ("--reporter", "--sort", "--module", "GENESIS_TEST_DIRECTORY")


def executable(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    path.chmod(path.stat().st_mode | stat.S_IXUSR)


@unittest.skipUnless(RUNNABLE, "needs sh and git")
class RunTestsTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="genesis-run-tests-")
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.repository = self.root / "repository"
        (self.repository / "scripts" / "workflow").mkdir(parents=True)
        for name in ("run_tests", "with_env"):
            executable(self.repository / "scripts" / "workflow" / name, (HERE / name).read_text())
        executable(self.repository / "scripts" / "setup" / "environment.sh", ENVIRONMENT_STUB)
        executable(self.root / "tools" / "gleam", GLEAM_STUB)
        self.dir = self.root / "state"
        self.dir.mkdir()

    def run_script(self, *files: str, failing: str = "") -> subprocess.CompletedProcess:
        env = {
            "PATH": "%s:/usr/bin:/bin" % (self.root / "tools"),
            "HOME": str(self.root),
            "PLANT_DIR": str(self.dir),
            "PLANT_FAILING_FILES": failing,
        }
        return subprocess.run(
            ["scripts/workflow/run_tests", *files],
            cwd=self.repository, env=env, capture_output=True, text=True, timeout=60,
        )

    def calls(self) -> list[str]:
        log = self.dir / "calls"
        return log.read_text().splitlines() if log.exists() else []

    def test_the_implementer_runs_one_chosen_file_by_the_positional_filter(self):
        guidance = (REPOSITORY / ".claude" / "agents" / "implementer.md").read_text()
        self.assertIn("scripts/workflow/run_tests test/<a>_test.gleam", guidance, "the builder's brief names the script")
        self.assertNotIn("GENESIS_TEST_FILES", guidance, "the variable the runner no longer reads is gone")
        done = self.run_script("test/a_test.gleam")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(
            self.calls(), ["%s|test -- test/a_test.gleam|loaded=yes" % self.repository],
            "one `gleam test -- FILE` run, started from the repository with the environment loaded",
        )

    def test_a_chosen_test_run_of_two_files_runs_each_file_once(self):
        done = self.run_script("test/b_test.gleam", "test/a_test.gleam", "test/b_test.gleam", failing="test/b_test.gleam")
        self.assertEqual(done.returncode, 1, "a file that failed fails the run: " + done.stdout + done.stderr)
        self.assertEqual(
            [call.split("|")[1] for call in self.calls()],
            ["test -- test/b_test.gleam", "test -- test/a_test.gleam"],
            "each file once, in the order named, and the failing first file did not stop the second",
        )
        self.assertEqual(self.run_script().returncode, 2, "no file named is a usage error")


class RemovedOptionTest(unittest.TestCase):
    def test_the_ci_workflow_names_no_removed_option(self):
        listed = subprocess.run(
            ["git", "ls-files", "check", "setup-check", ".github", ".claude", "scripts"],
            cwd=REPOSITORY, capture_output=True, text=True, check=True,
        ).stdout.splitlines()
        named = []
        for path in listed:
            # A test of a script may name an option to assert it is not given.
            if re.fullmatch(r"test_.*\.py", Path(path).name) or not (REPOSITORY / path).is_file():
                continue
            text = (REPOSITORY / path).read_text(errors="replace")
            named += ["%s names %s" % (path, option) for option in REMOVED if option in text]
        self.assertIn(".github/workflows/check.yml", listed)
        self.assertEqual(named, [], "the workflow and every script avoid what unitest 2.0.0 removed")


if __name__ == "__main__":
    unittest.main()
