"""scripts/workflow/repeat_tests.py: which test files it repeats, how it starts the runs, and how it
reports a failing one, tested on a planted repository.

Each test copies the script into a temporary git repository (a branch `feature` of
`main`) and runs that copy with a PATH whose `erl` is a stub standing in for the VM
that `./check` starts on the built code (run_built). The stub takes the arguments
the real VM takes (`-extra FILE --seed N --no-color`), keeps one line per start in
PLANT_REPEAT/starts.log (its ticket number, seed, file, how many stubs were alive
beside it, and the skip variables it was given), and prints what unitest prints:
the status line, the seed, and for a failing run a warning report and a crash report
before its status line, then the "Failures:" section. The log line
ends with the GENESIS_TEST_SEED_SALT the stub was given (test/support/fixed_seed.gleam reads it).

The `psql` stub stands in for the one the script asks how many connections the Postgres server has
free. It keeps one line per question in PLANT_REPEAT/psql.log (the connection variables it was
given and its arguments) and answers the three numbers the script's query selects, `max_connections`,
`superuser_reserved_connections` and the client backends in use, as PLANT_PSQL says: "MAX RESERVED
IN_USE" (default a roomy server) or "fail", which prints psql's own refusal and exits 2.

- PLANT_AT_ONCE=N: each of the first N stubs to start waits until all N have started
  (none leaves before the others have arrived), and fails when they have not within
  PLANT_RENDEZVOUS_POLLS tenths of a second (a guard against a script that never
  starts them together, not a time bound);
- PLANT_FAILS_ON_START=N: the Nth stub to start fails the way a run with one
  failing test does;
- PLANT_TIMES_OUT_ON_START=N: the Nth stub ends as unitest 2.0.0 ends a run in which a test hung, with
  the test named in the "Failures:" section and the message `Test timed out after 60000ms`; every
  stub logs the value of its `--timeout` argument in PLANT_REPEAT/timeouts.log;
- PLANT_KILLED_ON_START=N: the Nth stub is killed (signal 9) after printing its seed,
  so its output has no "Failures:" section;
- PLANT_HANGS_ON_START=N: the Nth stub never ends (the script's per-run limit kills it, and
  the run counts as failed);
- PLANT_LINGER=S: each stub stays alive S seconds after it logs its start, so stubs that the
  script starts at once overlap and the `alive` count of the log shows how many were together;
- the stub counts the busy processes the script started (its children whose command holds the spin's
  source, BUSY_SOURCE) and keeps their number as the last field of its log line and their pids in
  PLANT_REPEAT/busy.pids;
- a file named *load_dependent* fails (as a run with one failing test does) when, after one second,
  at least PLANT_CORES busy processes use 20% of a core or more beside it (a process that sleeps
  does not count): the planted stand-in for a test that fails only on a busy
  machine (a real load average takes a minute to rise and the shared machine's own load moves it);
- a file named *no_match* prints "No tests matched file <file>" and exits 1, as unitest does
  for a file with no test function (a support module named *_test.gleam);
- a file named *all_skipped* prints "0 passed, no failures, 3 skipped", as unitest does
  for a file whose tests are all skipped.

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_*.py'
"""

import ast
import contextlib
import importlib.util
import io
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPOSITORY = HERE.parent.parent
SCRIPT = HERE / "repeat_tests.py"


def load_script():
    """The script as a module, for the tests of its pure functions."""
    specification = importlib.util.spec_from_file_location("repeat_tests_under_test", SCRIPT)
    module = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(module)
    return module


WARM_UP_PHASES = load_script().WARM_UP_PHASES

RUNNABLE = shutil.which("git") is not None and shutil.which("sh") is not None

ERL_STUB = """#!/bin/sh
dir=$PLANT_REPEAT
while [ $# -gt 0 ]; do
  case "$1" in
    -extra) shift; break ;;
    *) shift ;;
  esac
done
file=$1
shift
seed=
timeout=none
while [ $# -gt 0 ]; do
  case "$1" in
    --seed) seed=$2; shift 2 ;;
    --timeout) timeout=$2; shift 2 ;;
    *) shift ;;
  esac
done
echo "timeout $timeout" >>"$dir/timeouts.log"
ticket=1
# A ticket is claimed by creating its file with noclobber (O_EXCL), which the shell does itself:
# the `mkdir` of Ubuntu 26.04's uutils coreutils lets two racing stubs both claim one ticket.
until (set -C; : >"$dir/ticket.$ticket") 2>/dev/null; do ticket=$((ticket + 1)); done
touch "$dir/alive.$$"
busy=$(ps -eo pid=,ppid=,args= | awk -v parent=$PPID -v mark='BUSY_MARK' '$2 == parent && index($0, mark) {print $1}')
busy_count=$(printf '%s\\n' $busy | grep -c .)
if [ -n "$busy" ]; then printf '%s\\n' $busy >>"$dir/busy.pids"; fi
alive() { ls "$dir" | grep -c '^alive\\.'; }
printf 'start %s seed %s file %s alive %s skip %s%s%s%s%s%s%s%s%s%s salt %s busy %s\\n' "$ticket" "$seed" "$file" "$(alive)" \\
  "$GENESIS_TEST_SKIP_SERIAL" "$GENESIS_TEST_SKIP_WORLD_DATA" \\
  "$GENESIS_TEST_SKIP_BOT_MEASURE_EXILE" "$GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION" "$GENESIS_TEST_SKIP_CLIENT_ROWS" "$GENESIS_TEST_SKIP_REAL_TABLES" "$GENESIS_TEST_SKIP_SPELL_SWEEP" "$GENESIS_TEST_SKIP_VENDOR_SWEEP" "$GENESIS_TEST_SKIP_ITEM_SWEEP" "$GENESIS_TEST_SKIP_QUEST_WALK" "$GENESIS_TEST_SEED_SALT" "$busy_count" >>"$dir/starts.log"
if [ -n "$PLANT_AT_ONCE" ] && [ "$ticket" -le "$PLANT_AT_ONCE" ]; then
  touch "$dir/arrived.$ticket"
  arrived() { ls "$dir" | grep -c '^arrived\\.'; }
  polls=0
  until [ "$(arrived)" -ge "$PLANT_AT_ONCE" ]; do
    sleep 0.1
    polls=$((polls + 1))
    if [ "$polls" -gt "${PLANT_RENDEZVOUS_POLLS:-300}" ]; then
      echo "only $(arrived) of $PLANT_AT_ONCE runs had started together"
      rm -f "$dir/alive.$$"
      exit 1
    fi
  done
fi
if [ -n "$PLANT_LINGER" ]; then sleep "$PLANT_LINGER"; fi
rm -f "$dir/alive.$$"
if [ "$ticket" = "$PLANT_FAILS_ON_START" ]; then
  echo "=WARNING REPORT==== 21-Nov-2026::05:30:02.454814 ==="
  echo "0x035B names quest 10525, which no giver in reach starts: the client would not have sent it"
  echo
  echo "planted_test.another_planted_test ... ok"
  echo "=CRASH REPORT==== 21-Nov-2026::05:30:02.454912 ==="
  echo "  crasher:"
  echo "    initial call: planted:run/0"
  echo "1 passed, 1 failures"
  echo "Finished in 3 milliseconds"
  echo "Seed: $seed"
  echo
  echo "Failures:"
  echo "1) planted_test.the_planted_rule_test (1ms)"
  echo "   $file:12"
  exit 1
fi
if [ "$ticket" = "$PLANT_TIMES_OUT_ON_START" ]; then
  echo "0 passed, 1 failures"
  echo "Finished in 60 seconds"
  echo "Seed: $seed"
  echo
  echo "Failures:"
  echo "1) planted_test.the_hung_planted_test (60.0s)"
  echo "   $file:15"
  echo "     Test timed out after 60000ms"
  exit 1
fi
if [ "$ticket" = "$PLANT_KILLED_ON_START" ]; then
  echo "Seed: $seed"
  kill -9 $$
fi
if [ "$ticket" = "$PLANT_HANGS_ON_START" ]; then
  echo "check WARNING: test planted_test:the_hung_test passed its 60000 ms deadline while waiting for: the planted read"
  for n in $(seq 1 30); do echo "later output $n"; done
  exec sleep 60
fi
case "$file" in
  *load_dependent*)
    sleep 1
    spinning=$(ps -o pcpu= -p $(printf '%s,' $busy | sed 's/,$//') 2>/dev/null | awk '$1 >= 20' | grep -c .)
    if [ "$spinning" -ge "$PLANT_CORES" ]; then
      echo "0 passed, 1 failures"
      echo "Seed: $seed"
      echo
      echo "Failures:"
      echo "1) planted_test.the_load_dependent_test (1ms)"
      echo "   $file:12"
      exit 1
    fi ;;
  *no_match*)
    echo "No tests matched file $file"
    exit 1 ;;
  *all_skipped*)
    echo "0 passed, no failures, 3 skipped"
    echo "Finished in 0 nanoseconds"
    echo "Seed: $seed"
    exit 0 ;;
esac
echo "2 passed, no failures"
echo "Finished in 3 milliseconds"
echo "Seed: $seed"
exit 0
"""

PSQL_STUB = """#!/bin/sh
printf 'host %s port %s user %s arguments %s\\n' "$PGHOST" "$PGPORT" "$PGUSER" "$*" >>"$PLANT_REPEAT/psql.log"
answer=${PLANT_PSQL:-1000 3 0}
if [ "$answer" = fail ]; then
  echo 'psql: error: connection to server on socket "/tmp/.s.PGSQL.5433" failed: No such file or directory' >&2
  exit 2
fi
set -- $answer
echo "$1|$2|$3"
"""


def executable(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    path.chmod(path.stat().st_mode | stat.S_IXUSR)


@unittest.skipUnless(RUNNABLE, "the repeat script's tests need git and sh here")
class PlantedRepeatCase(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="genesis-repeat-tests-")
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.repository = self.root / "repository"
        self.state = self.root / "state"
        self.state.mkdir()
        self.repository.mkdir()
        (self.repository / "scripts" / "workflow").mkdir(parents=True)
        shutil.copyfile(SCRIPT, self.repository / "scripts" / "workflow" / "repeat_tests.py")
        for package in ("alpha", "beta"):
            (self.repository / "build" / "dev" / "erlang" / package / "ebin").mkdir(parents=True)
        (self.repository / "test" / "nested").mkdir(parents=True)
        (self.repository / "src").mkdir()
        for path in (
            "test/unchanged_test.gleam",
            "test/changed_test.gleam",
            "test/support.gleam",
            "test/removed_test.gleam",
            "test/nested/deep_test.gleam",
            "src/server.gleam",
        ):
            (self.repository / path).write_text("// planted\n")
        executable(self.root / "tools" / "erl", ERL_STUB.replace("BUSY_MARK", load_script().BUSY_SOURCE))
        executable(self.root / "tools" / "psql", PSQL_STUB)
        self.git("init", "-q", "-b", "main")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "planted repository")
        self.git("checkout", "-q", "-b", "feature")

    def git(self, *arguments: str) -> str:
        done = subprocess.run(
            ["git", "-c", "user.name=Planted", "-c", "user.email=planted@example.invalid", *arguments],
            cwd=self.repository, capture_output=True, text=True, check=True,
        )
        return done.stdout.strip()

    def commit(self, message: str, *, change=(), add=(), remove=(), rename=()) -> None:
        for path in change:
            with open(self.repository / path, "a") as changed:
                changed.write("// changed on the branch\n")
        for path in add:
            (self.repository / path).parent.mkdir(parents=True, exist_ok=True)
            (self.repository / path).write_text("// added on the branch\n")
        for path in remove:
            (self.repository / path).unlink()
        for old, new in rename:
            (self.repository / old).rename(self.repository / new)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message)

    def commit_on_main(self, message: str, *, change) -> None:
        """A commit on main after the branch point, as another merged pull request makes."""
        self.git("checkout", "-q", "main")
        self.commit(message, change=change)
        self.git("checkout", "-q", "feature")

    def run_script(self, *arguments: str, **settings: str) -> subprocess.CompletedProcess:
        env = {
            "PATH": "%s:/usr/bin:/bin" % (self.root / "tools"),
            "HOME": str(self.root),
            "PLANT_REPEAT": str(self.state),
            "ERL_AFLAGS": "+hmqd off_heap",
        }
        env.update(settings)
        return subprocess.run(
            [sys.executable, "-I", "scripts/workflow/repeat_tests.py", *(arguments or ("main",))],
            cwd=self.repository, env=env, capture_output=True, text=True, timeout=120,
        )

    def starts(self) -> list[dict[str, str]]:
        log = self.state / "starts.log"
        if not log.exists():
            return []
        rows = []
        for line in log.read_text().splitlines():
            fields = line.split()
            rows.append({key: value for key, value in zip(fields[0::2], fields[1::2])})
        return rows


class RepeatTestsTest(PlantedRepeatCase):
    def test_it_runs_each_added_or_changed_test_file_and_no_other(self):
        self.commit(
            "change, add and rename test files",
            change=["test/changed_test.gleam", "test/support.gleam", "src/server.gleam"],
            add=[
                "test/added_test.gleam",
                "test/nested/another_test.gleam",
                "test/helper.gleam",
                "test/all_skipped_test.gleam",
            ],
            remove=["test/removed_test.gleam"],
            rename=[("test/nested/deep_test.gleam", "test/nested/moved_test.gleam")],
        )
        # Another pull request changes a test file on main after this branch began.
        self.commit_on_main("change a test file on main", change=["test/unchanged_test.gleam"])
        listed = [
            "test/added_test.gleam",
            "test/all_skipped_test.gleam",
            "test/changed_test.gleam",
            "test/nested/another_test.gleam",
            "test/nested/moved_test.gleam",
        ]
        self.assertEqual(self.run_script("--list", "main").stdout.splitlines(), listed)
        self.assertEqual(self.starts(), [], "--list starts no VM")
        # Eight starts in all over five files is under two each, so each gets two.
        done = self.run_script(GENESIS_REPEAT_RUNS="8", GENESIS_REPEAT_AT_ONCE="1")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        files = [row["file"] for row in self.starts()]
        self.assertEqual(set(files), set(listed), "a renamed file runs at its new path; no other file runs")
        for file in listed:
            if file != "test/all_skipped_test.gleam":
                self.assertEqual(files.count(file), 2, file)
        self.assertEqual(
            files.count("test/all_skipped_test.gleam"), 1, "a file that ran 0 tests is not started again"
        )
        self.assertIn("not repeated: test/all_skipped_test.gleam", done.stdout)
        self.assertIn("all 8 runs passed", done.stdout, "a run of 0 tests is not counted as passed")

    def test_a_file_unitest_reports_no_tests_matched_is_not_repeated_and_does_not_fail_the_job(self):
        self.commit("change a support module named like a test", add=["test/tools/helper_no_match_test.gleam"])
        done = self.run_script(GENESIS_REPEAT_RUNS="4", GENESIS_REPEAT_AT_ONCE="1")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        files = [row["file"] for row in self.starts()]
        self.assertEqual(files, ["test/tools/helper_no_match_test.gleam"], "it is started once, then no more")
        self.assertIn("not repeated: test/tools/helper_no_match_test.gleam", done.stdout)

    def test_it_refuses_to_start_when_the_message_queues_are_not_kept_off_the_heap(self):
        self.commit("change a test file", change=["test/changed_test.gleam"])
        for flags in ("", "+MIscs 4096", "+hmqd on_heap"):
            with self.subTest(ERL_AFLAGS=flags):
                done = self.run_script(ERL_AFLAGS=flags)
                self.assertEqual(done.returncode, 2, done.stdout + done.stderr)
                self.assertIn("scripts/setup/environment.sh", done.stdout)
                self.assertIn("+hmqd off_heap", done.stdout)
                self.assertEqual(self.starts(), [], "no VM is started")

    def test_no_changed_test_file_passes_without_a_run(self):
        self.commit(
            "change a support module, the server and delete a test",
            change=["test/support.gleam", "src/server.gleam"],
            remove=["test/removed_test.gleam"],
        )
        done = self.run_script()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(self.starts(), [], "no VM is started")
        self.assertIn("no added or changed test file", done.stdout)

    def test_each_run_has_its_own_seed_and_runs_start_at_once(self):
        self.commit("change a test file", change=["test/changed_test.gleam"])
        done = self.run_script(GENESIS_REPEAT_RUNS="6", GENESIS_REPEAT_AT_ONCE="3", PLANT_AT_ONCE="3")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        rows = self.starts()
        self.assertEqual(len(rows), 6)
        seeds = [row["seed"] for row in rows]
        self.assertTrue(all(re.fullmatch(r"\d+", seed) for seed in seeds), seeds)
        self.assertEqual(len(set(seeds)), 6, "every run has its own seed")
        # Each of the first three stubs waited until three were alive, so three started
        # together; no stub ever saw more than three beside it.
        self.assertEqual(max(int(row["alive"]) for row in rows), 3)
        # The tests that need the whole machine are skipped as ./check's test run skips them:
        # the stub prints the variables the first test run of ./check sets, in its order, and
        # the script sets each of them.
        checked = re.search(
            r"GENESIS_TEST_SKIP_SERIAL=1(?: GENESIS_TEST_SKIP_\w+=1)*", (REPOSITORY / "check").read_text()
        )
        self.assertIsNotNone(checked, "check sets the skip variables in its first test run")
        checked_variables = re.findall(r"(GENESIS_TEST_SKIP_\w+)=1", checked.group(0))
        # The one tag check's first run skips that the repeat runs: a changed file's tests that start a
        # real process are repeated like its others.
        checked_variables.remove("GENESIS_TEST_SKIP_REAL_PROCESS")
        printed = re.findall(r"\$(GENESIS_TEST_SKIP_\w+)", ERL_STUB)
        self.assertEqual(printed, checked_variables)
        # The script's own list is the one check sets, in its order: the stub only prints
        # what it is given, so a variable the script adds or reorders would pass above.
        script = ast.parse(SCRIPT.read_text())
        listed = next(
            ast.literal_eval(node.value)
            for node in script.body
            if isinstance(node, ast.Assign)
            and any(isinstance(target, ast.Name) and target.id == "SKIP_VARIABLES" for target in node.targets)
        )
        self.assertEqual(list(listed), checked_variables)
        self.assertEqual({row["skip"] for row in rows}, {"1111111111"})

    def test_each_run_gets_its_own_salt_and_a_failing_run_prints_the_command_that_repeats_it(self):
        self.commit("change a test file", change=["test/changed_test.gleam"])
        done = self.run_script(
            GENESIS_REPEAT_RUNS="6",
            GENESIS_REPEAT_AT_ONCE="3",
            PLANT_FAILS_ON_START="4",
            # A salt in the caller's environment is not the runs'.
            GENESIS_TEST_SEED_SALT="from-the-caller",
        )
        output = done.stdout + done.stderr
        self.assertEqual(done.returncode, 1, output)
        rows = self.starts()
        salts = [row["salt"] for row in rows]
        self.assertEqual(len(rows), 6)
        self.assertTrue(all(re.fullmatch(r"\d+", salt) for salt in salts), salts)
        self.assertEqual(len(set(salts)), 6, "every run has a salt of its own, so each rolls other dice")
        failing = next(row for row in rows if row["start"] == "4")
        self.assertIn(
            "repeat it: . scripts/setup/environment.sh && GENESIS_TEST_SEED_SALT=%s gleam test -- test/changed_test.gleam --seed %s --timeout 60000"
            % (failing["salt"], failing["seed"]),
            output,
            "the failing run's command names the salt its VM was given",
        )
        for row in rows:
            if row is not failing:
                self.assertNotIn("SALT=%s " % row["salt"], output, "a passing run's salt is not named")

    def test_one_failing_run_fails_it_naming_the_seed_and_test(self):
        self.commit("change two test files", change=["test/changed_test.gleam"], add=["test/added_test.gleam"])
        done = self.run_script(
            GENESIS_REPEAT_AT_ONCE="4",
            GENESIS_REPEAT_RUN_SECONDS="1",
            PLANT_FAILS_ON_START="7",
            PLANT_KILLED_ON_START="11",
            PLANT_HANGS_ON_START="15",
        )
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        rows = self.starts()
        self.assertEqual(len(rows), 40, "forty starts in all by default, split over the two files")
        self.assertEqual({row["file"] for row in rows}, {"test/changed_test.gleam", "test/added_test.gleam"})
        failing = {number: next(row for row in rows if row["start"] == number) for number in ("7", "11", "15")}
        output = done.stdout + done.stderr
        for row in failing.values():
            self.assertIn("seed %s" % row["seed"], output)
            self.assertIn(row["file"], output)
        self.assertIn("planted_test.the_planted_rule_test", output)
        self.assertIn("killed by signal 9", output, "a run with no Failures section is still reported")
        self.assertIn("still going after 1 seconds", output)
        self.assertIn("    check WARNING: test planted_test:the_hung_test", output, "a killed run names its open waits")
        self.assertIn("    later output 30", output, "a killed run prints its last lines")
        self.assertNotIn("later output 1\n", output, "only the last lines, not the whole log")
        for row in rows:
            if row not in failing.values():
                self.assertNotIn(row["seed"], output, "a passing run's seed is not named")
        self.assertIn("3 of 40 runs failed", output, "a killed run counts as failed")

    def test_repeat_tests_reports_a_timeout_as_a_failure_with_the_repeat_command(self):
        self.commit("change a test file", change=["test/changed_test.gleam"])
        done = self.run_script(GENESIS_REPEAT_RUNS="4", GENESIS_REPEAT_AT_ONCE="2", PLANT_TIMES_OUT_ON_START="3")
        output = done.stdout + done.stderr
        self.assertEqual(done.returncode, 1, output)
        rows = self.starts()
        timed_out = next(row for row in rows if row["start"] == "3")
        self.assertIn(
            "FAILED test/changed_test.gleam with seed %s (a test timed out after 60000ms)" % timed_out["seed"], output,
            "the run is named by its file and seed, and its reason is the timeout, not a bare exit status")
        self.assertIn("failing tests: planted_test.the_hung_planted_test", output)
        self.assertIn(
            "repeat it: . scripts/setup/environment.sh && GENESIS_TEST_SEED_SALT=%s gleam test -- test/changed_test.gleam --seed %s --timeout 60000"
            % (timed_out["salt"], timed_out["seed"]),
            output, "the command keeps the seed and the limit of the run that timed out")
        self.assertEqual((self.state / "timeouts.log").read_text().split("\n")[:-1], ["timeout 60000"] * 4, "every run is given the limit")
        self.assertIn("1 of 4 runs failed", output)

    def test_a_failing_run_prints_the_warnings_logged_before_its_failures_section(self):
        self.commit("change a test file", change=["test/changed_test.gleam"])
        done = self.run_script(GENESIS_REPEAT_RUNS="6", GENESIS_REPEAT_AT_ONCE="3", PLANT_FAILS_ON_START="4")
        output = done.stdout + done.stderr
        self.assertEqual(done.returncode, 1, output)
        refusal = "    0x035B names quest 10525, which no giver in reach starts: the client would not have sent it"
        self.assertEqual(output.count(refusal), 1, "the failing run's refusal line is printed, once")
        self.assertLess(output.index(refusal), output.index("Failures:"), "the warnings come before the section")
        self.assertNotIn("initial call: planted:run/0", output, "a crash report's lines are not warnings")
        self.assertNotIn("another_planted_test ... ok", output, "a warning report ends at its blank line")

    def test_a_run_the_tool_killed_fails_the_repeat(self):
        self.commit("change a test file", change=["test/changed_test.gleam"])
        done = self.run_script(
            GENESIS_REPEAT_RUNS="6",
            GENESIS_REPEAT_AT_ONCE="3",
            GENESIS_REPEAT_RUN_SECONDS="1",
            PLANT_HANGS_ON_START="4",
        )
        output = done.stdout + done.stderr
        self.assertEqual(done.returncode, 1, output)
        hung = next(row for row in self.starts() if row["start"] == "4")
        self.assertIn("FAILED test/changed_test.gleam with seed %s" % hung["seed"], output)
        self.assertIn("still going after 1 seconds and was killed", output)
        self.assertIn(
            "repeat it: . scripts/setup/environment.sh && GENESIS_TEST_SEED_SALT=%s gleam test -- test/changed_test.gleam --seed %s --timeout 60000"
            % (hung["salt"], hung["seed"]),
            output,
            "a killed run's command names its salt too",
        )
        self.assertIn("    check WARNING: test planted_test:the_hung_test", output, "the open waits are named")
        self.assertIn("1 of 6 runs failed", output)
        self.assertNotIn("all ", output.splitlines()[-1], "a repeat with a killed run never says all passed")


class WarmUpStallTest(unittest.TestCase):
    """A killed run is reported by the warm-up phase it was in, which its log's notices show."""

    NOTICES = tuple("warm-up done: %s after 1500 ms\n" % phase for phase in WARM_UP_PHASES)

    def killed_run_report(self, log_text: str) -> str:
        module = load_script()
        with tempfile.TemporaryDirectory(prefix="genesis-repeat-stall-") as folder:
            log = Path(folder) / "run-1.log"
            log.write_text(log_text)
            outcome = module.Outcome(module.Run(1, "test/slow_test.gleam", 7), "timed_out", "still going after 300 seconds and was killed", log)
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                module.report_timeout(outcome)
        return output.getvalue()

    def test_a_killed_run_is_reported_by_the_warm_up_phase_it_was_in(self):
        for index, phase in enumerate(WARM_UP_PHASES):
            with self.subTest("killed in %s" % phase):
                report = self.killed_run_report("seed 7\n" + "".join(self.NOTICES[:index]))
                self.assertIn("warm-up stalled in %s" % phase, report)
                self.assertNotIn("failing tests", report)
        with self.subTest("killed in tests"):
            report = self.killed_run_report("seed 7\n" + "".join(self.NOTICES) + "test/slow_test.gleam\n")
            self.assertIn("failing tests: none, the run never ended", report)
            self.assertNotIn("warm-up stalled", report)

    def test_the_warm_up_prints_the_notices_the_script_reads(self):
        text = (REPOSITORY / "test" / "genesis_prime_test.gleam").read_text()
        self.assertTrue('"%s' % load_script().WARM_UP_MARK in text, "the notice text starts with the mark the script reads")
        self.assertEqual(re.findall(r'warm_up_phase\("(\w+)"', text), list(WARM_UP_PHASES))


class VmsAtOnceTest(unittest.TestCase):
    def test_vms_at_once_follow_the_free_connections(self):
        vms_at_once = load_script().vms_at_once
        # (ceiling, free connections, connections one VM may hold, VMs at once)
        rows = [
            (12, 192, 16, 12),  # free covers the ceiling: the ceiling
            (12, 192 - 1, 16, 11),  # one connection short of the ceiling's 192: 11 VMs
            (12, 48, 16, 3),  # free covers 3 VMs: 3
            (12, 50, 16, 3),  # a part of a VM's connections is not a VM
            (12, 15, 16, 1),  # free below one VM: still 1, never 0
            (12, 0, 16, 1),  # nothing free: still 1
            (12, -4, 16, 1),  # more in use than the server allows: still 1
            (4, 1000, 16, 4),  # a ceiling below what free covers: the ceiling
            (1, 1000, 16, 1),
        ]
        for ceiling, free, per_vm, expected in rows:
            with self.subTest(ceiling=ceiling, free=free, per_vm=per_vm):
                self.assertEqual(vms_at_once(ceiling, free, per_vm), expected)


class BusyServerTest(PlantedRepeatCase):
    def test_a_run_on_a_busy_server_starts_fewer_vms_at_once(self):
        self.commit("change a test file", change=["test/changed_test.gleam"])
        # The server allows 100 and keeps 3 for its superuser; 47 are held by others (the
        # measured 41 to 47 of the ask-flake runs). 50 are free, which is 3 VMs of 16.
        done = self.run_script(
            GENESIS_REPEAT_RUNS="12",
            GENESIS_REPEAT_AT_ONCE="12",
            PLANT_PSQL="100 3 47",
            PLANT_AT_ONCE="3",  # the first 3 stubs wait for each other, so a slow start cannot lower the peak
            PLANT_LINGER="0.3",
        )
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        rows = self.starts()
        self.assertEqual(len(rows), 12, "every run still runs, a few at a time")
        self.assertEqual(
            max(int(row["alive"]) for row in rows), 3, "no more VMs are alive at once than the budget gives"
        )
        self.assertIn("3 VMs at once", done.stdout)
        self.assertIn("limited from 12", done.stdout, "the output says it was limited and from what")
        self.assertIn("50 connections free of 100", done.stdout, "and by which free count")
        self.assertNotIn("check WARNING:", done.stdout, "a read budget is no warning")
        # The server was asked once, with the connection defaults ./check uses.
        asked = (self.state / "psql.log").read_text().splitlines()
        self.assertEqual(len(asked), 1, asked)
        self.assertTrue(asked[0].startswith("host /tmp port 5433 user postgres arguments "), asked[0])

    def test_a_server_that_cannot_be_asked_starts_the_ceiling_and_says_so(self):
        self.commit("change a test file", change=["test/changed_test.gleam"])
        done = self.run_script(
            GENESIS_REPEAT_RUNS="8",
            GENESIS_REPEAT_AT_ONCE="4",
            PLANT_PSQL="fail",
            PLANT_AT_ONCE="4",
        )
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(max(int(row["alive"]) for row in self.starts()), 4, "the ceiling of VMs starts together")
        warnings = [line for line in done.stdout.splitlines() if line.startswith("check WARNING:")]
        self.assertEqual(len(warnings), 1, done.stdout)
        self.assertIn("connection budget", warnings[0])
        self.assertIn("psql: error: connection to server", warnings[0], "the warning names why the budget was not read")
        self.assertIn("4 VMs at once", done.stdout)


REPEAT_STEP = "Repeat the added or changed test files"
WORKFLOW = REPOSITORY / ".github" / "workflows" / "check.yml"


def alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


class UnderLoadTest(PlantedRepeatCase):
    """The tests of the load option. Their names end in _test, as the step's test list gives them, so
    load_tests below collects them (unittest collects only names that start with test)."""

    def busy_pids(self) -> list[int]:
        log = self.state / "busy.pids"
        return [int(line) for line in log.read_text().split()] if log.exists() else []

    def the_load_option_starts_one_busy_process_per_core_test(self):
        # With 12 cores, 12 busy processes: the proof run's load average was 9 to 19 on 12 cores.
        module = load_script()
        with mock.patch.object(module.os, "process_cpu_count", return_value=12):
            wanted = module.cores()
        self.assertEqual(wanted, 12)
        with mock.patch.object(module, "busy_command", return_value=["sleep", "60"]):
            with module.under_load(wanted) as processes:
                self.assertEqual(len(processes), 12)
                self.assertTrue(all(process.poll() is None for process in processes), "all 12 run")
        # And on the planted run: each VM starts beside as many busy processes as this machine has cores.
        self.commit("change a test file", change=["test/changed_test.gleam"])
        done = self.run_script("--load", "main", GENESIS_REPEAT_RUNS="3", GENESIS_REPEAT_AT_ONCE="1")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        cores = os.process_cpu_count() or 1
        self.assertEqual({row["busy"] for row in self.starts()}, {str(cores)})

    def every_busy_process_is_stopped_when_the_repeat_ends_test(self):
        self.commit("change a test file", change=["test/changed_test.gleam"])
        for label, settings, returncode in (
            ("a passing run", {}, 0),
            ("a failing run", {"PLANT_FAILS_ON_START": "2"}, 1),
        ):
            with self.subTest(label):
                for earlier in self.state.iterdir():  # each repeat numbers its starts from 1
                    earlier.unlink()
                done = self.run_script("--load", "main", GENESIS_REPEAT_RUNS="3", GENESIS_REPEAT_AT_ONCE="1", **settings)
                self.assertEqual(done.returncode, returncode, done.stdout + done.stderr)
                started = self.busy_pids()
                self.assertGreater(len(started), 0, "the run had busy processes to stop")
                self.assertEqual([pid for pid in started if alive(pid)], [], "none is left")
        # An exception in the loop: the busy processes are stopped as it leaves.
        module = load_script()
        with mock.patch.object(module, "busy_command", return_value=["sleep", "60"]):
            with self.assertRaises(RuntimeError):
                with module.under_load(3) as processes:
                    self.assertEqual(len(processes), 3)
                    raise RuntimeError("the loop failed")
        self.assertTrue(all(process.poll() is not None for process in processes), "none is left")

    def a_run_without_the_load_option_starts_no_busy_process_test(self):
        self.commit("change a test file", change=["test/changed_test.gleam"])
        done = self.run_script(GENESIS_REPEAT_RUNS="4", GENESIS_REPEAT_AT_ONCE="2")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual({row["busy"] for row in self.starts()}, {"0"})
        self.assertEqual(self.busy_pids(), [])

    def a_planted_test_that_fails_only_under_load_fails_the_repeat_test(self):
        self.commit("add a test that depends on the load", add=["test/load_dependent_test.gleam"])
        cores = str(os.process_cpu_count() or 1)
        settings = {"GENESIS_REPEAT_RUNS": "4", "GENESIS_REPEAT_AT_ONCE": "2", "PLANT_CORES": cores}
        without = self.run_script("main", **settings)
        self.assertEqual(without.returncode, 0, without.stdout + without.stderr)
        under = self.run_script("--load", "main", **settings)
        self.assertEqual(under.returncode, 1, under.stdout + under.stderr)
        self.assertIn("FAILED test/load_dependent_test.gleam", under.stdout)
        self.assertIn("planted_test.the_load_dependent_test", under.stdout)

    def the_ci_repeat_job_asks_for_the_load_option_test(self):
        # A busy process per core beside 4 VMs on the 4-core runner starved the VMs' warm-up (runs 49333564869,
        # 49369865241, 49374468622), so the CI command does not ask for the option.
        text = WORKFLOW.read_text()
        job = text[text.index("\n  repeat:\n") : text.index("\n  warm-caches:\n")]
        step = job[job.index("- name: %s" % REPEAT_STEP) :]
        command = next(line for line in step.splitlines() if line.strip().startswith("run:"))
        self.assertRegex(command, r"repeat_tests\.py ")
        self.assertNotIn("--load", command)


def load_tests(loader, tests, pattern):
    """Adds the tests whose names end in _test (unittest collects only the names that start with test)."""
    for name in dir(UnderLoadTest):
        if name.endswith("_test"):
            tests.addTest(UnderLoadTest(name))
    return tests


if __name__ == "__main__":
    unittest.main()
