"""scripts/workflow/run_tests and the names of the options unitest 2.0.0 removed.

A planted copy of the repository's scripts holds a planted scripts/setup/environment.sh (it records that it
was loaded) and a planted `gleam` first on the PATH (it records its working folder and arguments in
PLANT_DIR/calls and its ERL_FLAGS in PLANT_DIR/flags, stays while PLANT_DIR/hold exists, writes the report it was given a path for, as unitest does when a
run ends, and exits with status 1 when it was given a test PLANT_FAILING_TESTS names).
A run names its tests from the files, so the planted repository holds test files of its own.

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

# The report's path is the argument after --json-report.
REPORT_WRITTEN = """previous=
for argument in "$@"; do
  [ "$previous" != --json-report ] || echo '{}' >"$argument"
  previous=$argument
done"""

GLEAM_STUB = """#!/bin/sh
echo "$ERL_FLAGS" >>"$PLANT_DIR/flags"
echo "$PWD|$*|loaded=${PLANT_ENVIRONMENT_LOADED:-no}" >>"$PLANT_DIR/calls"
while [ -e "$PLANT_DIR/hold" ]; do sleep 0.05; done
%s
for failing in $PLANT_FAILING_TESTS; do
  case " $* " in *" $failing "*) exit 1 ;; esac
done
exit 0
""" % REPORT_WRITTEN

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
        for name in ("a", "b", "c"):
            self.plant_tests("test/%s_test.gleam" % name, "%s_works_test" % name)
        self.dir = self.root / "state"
        self.dir.mkdir()
        self.temporary = self.root / "temporary"
        self.temporary.mkdir()

    def plant_tests(self, file: str, *names: str) -> None:
        path = self.repository / file
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("".join("pub fn %s() -> Nil {\n  Nil\n}\n\n" % name for name in names))

    def environment(self, failing: str = "", **settings: str | None) -> dict[str, str]:
        """The run's environment; a setting given as None is left out, so its default holds."""
        # One place, and the machine's free memory decides nothing, unless a test sets them.
        chosen = {
            "PATH": "%s:%s:/usr/bin:/bin" % (self.root / "tools", Path(sys.executable).parent),
            "HOME": str(self.root),
            "TMPDIR": str(self.temporary),
            "PLANT_DIR": str(self.dir),
            "PLANT_FAILING_TESTS": failing,
            "GENESIS_TEST_PLACES": "1",
            "GENESIS_TEST_FREE_FLOOR": "0",
            **settings,
        }
        return {name: value for name, value in chosen.items() if value is not None}

    def run_script(self, *files: str, failing: str = "", **settings: str | None) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["scripts/workflow/run_tests", *files], cwd=self.repository,
            env=self.environment(failing, **settings), capture_output=True, text=True, timeout=60,
        )

    def start_held(self, file: str, **settings: str | None) -> subprocess.Popen:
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
        # The report's path is a new temporary name in every run.
        return re.sub(r" --json-report [^|\s]+", "", log.read_text()).splitlines() if log.exists() else []

    def test_the_implementer_runs_a_chosen_file_by_the_names_of_its_tests(self):
        guidance = (REPOSITORY / ".claude" / "agents" / "implementer.md").read_text()
        self.assertIn("scripts/workflow/run_tests test/<a>_test.gleam", guidance, "the builder's brief names the script")
        self.assertNotIn("GENESIS_TEST_FILES", guidance, "the variable the runner no longer reads is gone")
        self.plant_tests("test/link/d_test.gleam", "first_test", "second_2_test")
        with open(self.repository / "test/link/d_test.gleam", "a") as file:
            file.write("fn private_test() {\n}\n\npub fn helper() {\n}\n\n// pub fn commented_test() {\n")
        done = self.run_script("test/link/d_test.gleam")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(
            self.calls(),
            ["%s|test -- --test link/d_test.first_test --test link/d_test.second_2_test|loaded=yes" % self.repository],
            "the file's public tests by name, started from the repository with the environment loaded",
        )

    def test_a_run_of_several_files_starts_the_runner_once_with_each_file_once(self):
        done = self.run_script("test/b_test.gleam", "test/a_test.gleam", "test/b_test.gleam", failing="b_test.b_works_test")
        self.assertEqual(done.returncode, 1, "a test that failed fails the run: " + done.stdout + done.stderr)
        self.assertEqual(
            [call.split("|")[1] for call in self.calls()],
            ["test -- --test b_test.b_works_test --test a_test.a_works_test"],
            "one start-up for the whole run",
        )

    def test_a_run_whose_test_vm_died_fails_though_gleam_exits_0(self):
        # `gleam test` (1.19.2) exits 0 when the VM it started aborts, so only the missing report tells.
        executable(self.root / "tools" / "gleam", "#!/bin/sh\nexit 0\n")
        done = self.run_script("test/a_test.gleam")
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn("the test VM died before the run ended", done.stderr)

    def test_a_run_that_names_no_file_or_a_file_with_no_test_runs_nothing(self):
        self.assertEqual(self.run_script().returncode, 2, "no file named is a usage error")
        self.plant_tests("test/support/helper.gleam", "helper")
        for file in ("test/support/helper.gleam", "test/absent_test.gleam", "src/a_test.gleam"):
            with self.subTest(file=file):
                done = self.run_script("test/a_test.gleam", file)
                self.assertEqual(done.returncode, 2, done.stderr)
                self.assertIn(file, done.stderr, "the refusal names the file")
        self.assertEqual(self.calls(), [])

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
                next_run = self.start_held("test/b_test.gleam", GENESIS_TEST_WAIT_SECONDS="5")
                next_run.send_signal(signal.SIGTERM)
                next_run.wait(timeout=30)
                self.assertEqual(list(self.temporary.iterdir()), [], "a stopped run removes its report's folder")

    def test_a_daemon_a_finished_run_leaves_behind_does_not_hold_the_place(self):
        executable(self.root / "tools" / "gleam", "#!/bin/sh\nsleep 5 >/dev/null 2>&1 &\n%s\nexit 0\n" % REPORT_WRITTEN)
        for _ in range(2):
            done = self.run_script("test/a_test.gleam", GENESIS_TEST_WAIT_SECONDS="0")
            self.assertEqual(done.returncode, 0, done.stderr)

    def test_no_run_starts_while_free_memory_is_under_the_floor(self):
        done = self.run_script("test/a_test.gleam", GENESIS_TEST_FREE_FLOOR="101", GENESIS_TEST_WAIT_SECONDS="0")
        self.assertEqual(done.returncode, 75, done.stderr)
        self.assertIn("free memory", done.stderr)
        self.assertEqual(self.calls(), [])
        # A reading that is always 0 would hold every run back.
        done = self.run_script("test/a_test.gleam", GENESIS_TEST_FREE_FLOOR="1", GENESIS_TEST_WAIT_SECONDS="0")
        self.assertEqual(done.returncode, 0, done.stderr)

    def test_a_run_has_three_schedulers_unless_a_setting_or_the_callers_own_flags_say_otherwise(self):
        for settings, flags in (
            ({}, "+S 3:3"),
            ({"GENESIS_TEST_CORES": "5"}, "+S 5:5"),
            # The VM takes the later of two +S flags.
            ({"ERL_FLAGS": "+S 6:6 +x"}, "+S 3:3 +S 6:6 +x"),
        ):
            with self.subTest(settings=settings):
                self.assertEqual(self.run_script("test/a_test.gleam", **settings).returncode, 0)
                self.assertEqual((self.dir / "flags").read_text().splitlines()[-1], flags)

    def start_waiting(self, file: str, waiting: int) -> subprocess.Popen:
        """A run that has joined the line behind a held run, which then has `waiting` runs in it."""
        run = subprocess.Popen(
            ["scripts/workflow/run_tests", file], cwd=self.repository, env=self.environment(),
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True,
        )
        self.addCleanup(run.stderr.close)
        self.addCleanup(run.wait)
        self.addCleanup(run.kill)
        self.assertIn("waiting for another test run", run.stderr.readline())
        self.assertEqual(len(self.tickets()), waiting)
        return run

    def tickets(self) -> list[Path]:
        return list((self.root / ".genesis-prime" / "locks").glob("test-ticket-*"))

    def test_waiting_runs_start_in_the_order_they_came(self):
        first = self.start_held("test/a_test.gleam")
        older = self.start_waiting("test/b_test.gleam", waiting=1)
        younger = self.start_waiting("test/c_test.gleam", waiting=2)
        # The older run cannot look while it is stopped, so only the line keeps the younger from the free place.
        older.send_signal(signal.SIGSTOP)
        self.addCleanup(older.send_signal, signal.SIGCONT)
        self.release()
        self.assertEqual(first.wait(timeout=30), 0)
        with self.assertRaises(subprocess.TimeoutExpired, msg="the younger run looks once a second and stays in line"):
            younger.wait(timeout=3)
        self.assertEqual(len(self.calls()), 1, "the place is free and the younger run did not take it")
        older.send_signal(signal.SIGCONT)
        self.assertEqual([older.wait(timeout=30), younger.wait(timeout=30)], [0, 0])
        self.assertEqual([call.split("--test ")[1][0] for call in self.calls()], ["a", "b", "c"])
        self.assertEqual(self.tickets(), [], "a run that got its place leaves the line")

    def test_a_run_that_gave_up_or_was_killed_in_the_line_holds_nobody_back(self):
        first = self.start_held("test/a_test.gleam")
        self.assertEqual(self.run_script("test/b_test.gleam", GENESIS_TEST_WAIT_SECONDS="0").returncode, 75)
        self.assertEqual(self.tickets(), [], "a run that gave up leaves the line")
        killed = self.start_waiting("test/b_test.gleam", waiting=1)
        killed.kill()
        killed.wait(timeout=30)
        self.release()
        self.assertEqual(first.wait(timeout=30), 0)
        self.assertEqual(self.run_script("test/c_test.gleam", GENESIS_TEST_WAIT_SECONDS="0").returncode, 0)
        self.assertEqual(self.tickets(), [], "the killed run's ticket is cleared away")

    def test_as_many_runs_go_at_once_as_there_are_places_four_unless_set(self):
        for places, runs in (("2", 2), (None, 4)):
            with self.subTest(places=places):
                before = len(self.calls())
                settings = {"GENESIS_TEST_PLACES": places, "GENESIS_TEST_WAIT_SECONDS": "0"}
                held = [self.start_held("test/a_test.gleam", **settings) for _ in range(runs)]
                refused = self.run_script("test/c_test.gleam", **settings)
                self.assertEqual(refused.returncode, 75, "one run more has no place")
                self.assertEqual(len(self.calls()) - before, runs)
                self.release()
                self.assertEqual([run.wait(timeout=30) for run in held], [0] * runs)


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
