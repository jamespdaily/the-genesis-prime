"""scripts/workflow/run_tests and the names of the options unitest 2.0.0 removed.

A planted copy of the repository's scripts holds a planted scripts/setup/environment.sh (it records that it
was loaded) and a planted `gleam` first on the PATH (it records its working folder and arguments in
PLANT_DIR/calls, stays while PLANT_DIR/hold exists, and exits with the status PLANT_STATUS_OF_FILE names for the file it was given).

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_run_tests.py'
"""

import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPOSITORY = HERE.parent.parent

RUNNABLE = shutil.which("sh") is not None and shutil.which("git") is not None

GLEAM_STUB = """#!/bin/sh
echo "$PWD|$*|loaded=${PLANT_ENVIRONMENT_LOADED:-no}" >>"$PLANT_DIR/calls"
while [ -e "$PLANT_DIR/hold" ]; do sleep 0.05; done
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
        for name in ("run_tests", "with_env", "test_place.py"):
            executable(self.repository / "scripts" / "workflow" / name, (HERE / name).read_text())
        executable(self.repository / "scripts" / "setup" / "environment.sh", ENVIRONMENT_STUB)
        executable(self.root / "tools" / "gleam", GLEAM_STUB)
        self.dir = self.root / "state"
        self.dir.mkdir()

    def environment(self, failing: str = "", **settings: str) -> dict[str, str]:
        # The load of the machine that runs these tests decides nothing unless a test sets the limit.
        return {
            "PATH": "%s:%s:/usr/bin:/bin" % (self.root / "tools", Path(sys.executable).parent),
            "HOME": str(self.root),
            "PLANT_DIR": str(self.dir),
            "PLANT_FAILING_FILES": failing,
            "GENESIS_TEST_LOAD_LIMIT": "100000",
            **settings,
        }

    def run_script(self, *files: str, failing: str = "", **settings: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["scripts/workflow/run_tests", *files], cwd=self.repository,
            env=self.environment(failing, **settings), capture_output=True, text=True, timeout=60,
        )

    def start_held(self, file: str, **settings: str) -> subprocess.Popen:
        """A run whose planted gleam has started and stays until `release`."""
        (self.dir / "hold").touch()
        started = len(self.calls()) + 1
        run = subprocess.Popen(
            ["scripts/workflow/run_tests", file], cwd=self.repository, env=self.environment(**settings),
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        self.addCleanup(run.wait)
        self.addCleanup(self.release)
        deadline = time.monotonic() + 10
        while len(self.calls()) < started:
            self.assertLess(time.monotonic(), deadline, "the held run never started")
            time.sleep(0.02)
        return run

    def release(self) -> None:
        (self.dir / "hold").unlink(missing_ok=True)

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

    def test_a_run_waits_for_the_place_another_run_holds(self):
        first = self.start_held("test/a_test.gleam")
        refused = self.run_script("test/b_test.gleam", GENESIS_TEST_WAIT_SECONDS="0")
        self.assertEqual(refused.returncode, 75, refused.stderr)
        self.assertIn("NOTHING WAS RUN", refused.stderr)
        self.assertEqual(len(self.calls()), 1, "the second run started no test")
        self.release()
        self.assertEqual(first.wait(timeout=30), 0)
        self.assertEqual(self.run_script("test/b_test.gleam").returncode, 0)
        self.assertEqual(len(self.calls()), 2, "the place was free once the first run ended")

    def test_a_killed_holder_keeps_its_place_until_its_run_has_ended(self):
        first = self.start_held("test/a_test.gleam")
        first.send_signal(signal.SIGKILL)
        first.wait(timeout=30)
        refused = self.run_script("test/b_test.gleam", GENESIS_TEST_WAIT_SECONDS="0")
        self.assertEqual(refused.returncode, 75, "the planted gleam of the killed run still runs")
        self.assertEqual(len(self.calls()), 1)
        self.release()
        self.assertEqual(self.run_script("test/b_test.gleam", GENESIS_TEST_WAIT_SECONDS="10").returncode, 0)

    def test_a_stopped_run_stops_its_tests_and_frees_the_place(self):
        # A shell starts a background command with the interrupt ignored, and every process below inherits that.
        self.addCleanup(signal.signal, signal.SIGINT, signal.signal(signal.SIGINT, signal.SIG_IGN))
        for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            with self.subTest(number=number):
                run = self.start_held("test/a_test.gleam")
                run.send_signal(number)
                self.assertNotEqual(run.wait(timeout=30), 0)
                # `hold` is still there, so the place is free only because the planted gleam was stopped.
                self.start_held("test/b_test.gleam", GENESIS_TEST_WAIT_SECONDS="5").send_signal(signal.SIGTERM)

    def test_a_daemon_a_finished_run_leaves_behind_does_not_hold_the_place(self):
        executable(self.root / "tools" / "gleam", "#!/bin/sh\nsleep 5 >/dev/null 2>&1 &\nexit 0\n")
        for _ in range(2):
            done = self.run_script("test/a_test.gleam", GENESIS_TEST_WAIT_SECONDS="0")
            self.assertEqual(done.returncode, 0, done.stderr)

    def test_no_run_starts_while_the_load_is_over_the_limit(self):
        done = self.run_script("test/a_test.gleam", GENESIS_TEST_LOAD_LIMIT="0", GENESIS_TEST_WAIT_SECONDS="0")
        self.assertEqual(done.returncode, 75, done.stderr)
        self.assertIn("load", done.stderr)
        self.assertEqual(self.calls(), [])

    def test_two_places_let_two_runs_go_at_once(self):
        two = {"GENESIS_TEST_PLACES": "2", "GENESIS_TEST_WAIT_SECONDS": "0"}
        self.start_held("test/a_test.gleam", **two)
        self.start_held("test/b_test.gleam", **two)
        self.assertEqual(self.run_script("test/c_test.gleam", **two).returncode, 75, "a third run has no place")
        self.assertEqual(len(self.calls()), 2)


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
