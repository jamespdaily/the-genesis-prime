"""./check: what the script does with the parts it runs, tested on a planted repository.

Each test copies ./check and scripts/setup/environment.sh into a temporary
repository and runs that copy with a PATH of planted tools, so no test touches
the real toolchain, the real database or the real client:

- ./setup-check is a stub that succeeds (after PLANT_SETUP_SECONDS, when set), or
  fails when PLANT_SETUP_FAILS is set;
- `gleam` and `psql` are stubs that write their command line to PLANT_LOG and
  succeed (the `psql` that drops the database takes PLANT_PSQL_DROP_SECONDS
  first, when set, and the one that creates it takes PLANT_PSQL_CREATE_SECONDS
  first, when set, and fails when PLANT_PSQL_CREATE_FAILS is set; `gleam format` takes PLANT_FORMAT_SECONDS, or ends its own
  shell without a word when PLANT_FORMAT_KILLS_PARENT is set), except that `gleam format --check` fails when a file under src,
  test or dev holds PLANTED_FORMAT_ERROR, and any `gleam` run of tests (a `test`
  or a `run -m` of a module other than glinter, squirrel and table_generator)
  fails, when it runs the tests tagged code_rule (a run with no `--tag`, or
  `--tag code_rule`), when a file under test/code_rule holds PLANTED_BREACH, and,
  when it runs the tests tagged registry (a run with no `--tag`, or `--tag
  registry`), when a file under test holds PLANTED_REGISTRY_FAILURE; a test run
  takes PLANT_GLEAM_TEST_SECONDS and dies by the signal PLANT_GLEAM_TEST_ABORTS names (ABRT is
  signal 6, KILL is 9), after it listed its tests, and `gleam run -m glinter` takes
  PLANT_GLINTER_SECONDS, and `gleam run -m tools/table_generator` fails when PLANT_GENERATOR_FAILS is set; with
  PLANT_RENDEZVOUS set, the plain test run (`gleam test -- --workers N`) waits until
  glinter, table_generator, squirrel, the world-data run and the boot-test run have each started, so a part
  that is not run beside the test run makes it fail;
- `erl` is a stub that stands in for the VM the check starts on the built code
  (run_built): it writes its whole command line to PLANT_LOG.erl, turns it into the
  `gleam test -- ARGS` or `gleam run -m MODULE ARGS` the program is, and runs the `gleam`
  stub on that with PLANT_AS=built, so every behaviour above applies to it and the
  commands log shows `built test -- ARGS` for a start of the built code and
  `gleam ...` only for what compiles; a test run given `--json-report PATH` is logged with the
  path as `REPORT` (the real path is in $PLANT_LOG.report_path), and the stub copies to it the report
  planted for it in $PLANT_LOG.report.workers (the run with workers), $PLANT_LOG.report.serial (the
  run of the tag serial), $PLANT_LOG.report.TAG (any other tag) or $PLANT_LOG.report.rerun (a run of
  tests named again with one worker), in unitest's own layout, and writes
  none when no file is planted; a run given GENESIS_TEST_TIME_FILE appends to it what is planted in
  $PLANT_LOG.times.NAME, NAME as the report's; PLANT_DIES_BEFORE_REPORT makes such a run exit 1 after it listed its
  tests, with no report; every test run prints unitest's `N passed` line
  (N is PLANT_PASSED_FIRST for the run with no tag, PLANT_PASSED_SERIAL for the serial run,
  PLANT_PASSED_GAPS for the run of the tag gaps, PLANT_PASSED_CODE_RULE for the tag code_rule,
  PLANT_PASSED_REGISTRY for the tag registry,
  PLANT_PASSED_BOT_MEASURE for the tags bot_measure_exile and bot_measure_dominion);
  the GENESIS_TEST_SHARD each run was given is in $PLANT_LOG.shard;
- `python3.13` is the real one, except for the run the stub stands in for:
  check_facts.py, which succeeds at once, and fails when the fact file holds
  PLANTED_FACT_ERROR;
- the client query process's scripts are the real check_support.py (with the
  query_client.py and ghidra_env.py it imports) and formulas_by_hand.py with
  one planted test file whose test is gated by
  check_support.integration_only, so the gate is the real one.

- the planted repository is a git repository on a branch `feature` of `main`
  (the planted files are the first commit), because branch-current and the
  scope compare the branch with its merge base with main.

A planted run costs about two seconds, so tests that only read what one run
printed or logged share it (`shared_run`), the whole file stays under a minute,
and tests of what does not depend on the parts' work run `./check fast`, which
has six parts instead of all of them.

The part names are the ones ./check prints.

Run: python3.13 -I -m unittest discover -s scripts/setup -p 'test_*.py'
"""

import json
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import tomllib
import unittest
from dataclasses import dataclass
from pathlib import Path

from test_check_workflow import legs as workflow_legs

HERE = Path(__file__).resolve().parent
REPOSITORY = HERE.parent.parent
CHECK = REPOSITORY / "check"
NIGHTLY = REPOSITORY / ".github" / "workflows" / "nightly.yml"
SCRIPTS = Path(".claude") / "skills" / "decoding-the-client" / "scripts"
LIVE_SCRIPTS = Path(".claude") / "skills" / "playing-live" / "scripts"
PYTHON = shutil.which("python3.13")

# The one module of the quick set the planted repository holds.
PLANTED_QUICK_MODULE = "test_planted_quick.py"

RUNNABLE = PYTHON is not None and shutil.which("bash") is not None and CHECK.is_file()

# The commands `gleam run -m MODULE` the check makes that are not a run of tests.
NOT_TEST_RUNS = ("glinter", "squirrel", "tools/table_generator")

GLEAM_STUB = """#!/bin/sh
as=${PLANT_AS:-gleam}
# A limit of a part's own (--timeout other than 60000) is taken out of the arguments, so the
# tests of what each part runs stay as they are, and is logged beside the command, for the test
# of the limits.
limit=
count=$#
while [ "$count" -gt 0 ]; do
  argument=$1
  shift
  count=$((count - 1))
  if [ "$argument" = --timeout ] && [ "$1" != 60000 ]; then
    limit=$1
    shift
    count=$((count - 1))
    continue
  fi
  set -- "$@" "$argument"
done
# The command as logged: the path after --json-report is shown as REPORT, and kept in report.
args=
plain=
report=
previous=
for argument in "$@"; do
  if [ "$previous" = --json-report ]; then
    report=$argument
    shown=REPORT
    echo "$argument" >>"$PLANT_LOG.report_path"
  else
    shown=$argument
    [ "$argument" = --json-report ] || plain="${plain:+$plain }$argument"
  fi
  args="${args:+$args }$shown"
  previous=$argument
done
[ -z "$limit" ] || echo "$as $args limit=$limit" >>"$PLANT_LOG.limit"
echo "$as $args" >>"$PLANT_LOG"
# The run's name, which is the suffix of what is planted for it: "rerun" for a run of tests named
# again with one worker, else "serial", its tag, or "workers" for the run with no tag.
case "$*" in
  *"--workers 1 "*"--test "*) name=rerun ;;
  *"--tag serial"*) name=serial ;;
  *"--tag "*)
    name="$*"
    name=$(echo "${name##*--tag }" | cut -d' ' -f1)
    ;;
  *) name=workers ;;
esac
echo "$as $args GENESIS_TEST_SKIP_SERIAL=$GENESIS_TEST_SKIP_SERIAL GENESIS_TEST_SKIP_WORLD_DATA=$GENESIS_TEST_SKIP_WORLD_DATA GENESIS_TEST_SKIP_REAL_PROCESS=$GENESIS_TEST_SKIP_REAL_PROCESS GENESIS_TEST_SKIP_BOT_MEASURE_EXILE=$GENESIS_TEST_SKIP_BOT_MEASURE_EXILE GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION=$GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION GENESIS_TEST_SKIP_CLIENT_ROWS=$GENESIS_TEST_SKIP_CLIENT_ROWS GENESIS_TEST_SKIP_REAL_TABLES=$GENESIS_TEST_SKIP_REAL_TABLES GENESIS_TEST_SKIP_SPELL_SWEEP=$GENESIS_TEST_SKIP_SPELL_SWEEP GENESIS_TEST_SKIP_VENDOR_SWEEP=$GENESIS_TEST_SKIP_VENDOR_SWEEP GENESIS_TEST_SKIP_ITEM_SWEEP=$GENESIS_TEST_SKIP_ITEM_SWEEP GENESIS_TEST_SKIP_QUEST_WALK=$GENESIS_TEST_SKIP_QUEST_WALK" >>"$PLANT_LOG.environment"
echo "$as $args shard=$GENESIS_TEST_SHARD" >>"$PLANT_LOG.shard"
[ -z "$DATABASE_URL" ] || echo "$as $args url=$DATABASE_URL" >>"$PLANT_LOG.url"
[ -z "$GENESIS_WHOLE_DATA" ] || echo "$as $args GENESIS_WHOLE_DATA=$GENESIS_WHOLE_DATA" >>"$PLANT_LOG.whole_data"
if [ -n "$PLANT_RENDEZVOUS" ]; then
  rendezvous="$PLANT_LOG.rendezvous"
  mkdir -p "$rendezvous"
  await() {
    for name in "$@"; do
      waited=0
      until [ -f "$rendezvous/$name" ]; do
        sleep 0.1
        waited=$((waited + 1))
        if [ "$waited" -gt "${PLANT_RENDEZVOUS_POLLS:-300}" ]; then
          echo "$name had not started while the test run was running"
          exit 1
        fi
      done
    done
  }
  case "$plain" in
    "run -m glinter") touch "$rendezvous/glinter" ;;
    "run -m tools/table_generator check") touch "$rendezvous/table_generator" ;;
    "run -m squirrel check") touch "$rendezvous/squirrel" ;;
    "test -- --tag world_data") touch "$rendezvous/world_data" ;;
    "test -- --tag real_process "*) touch "$rendezvous/real_process" ;;
    "test -- --tag real_tables") touch "$rendezvous/real_tables" ;;
    "test -- --tag spell_sweep") touch "$rendezvous/spell_sweep" ;;
    "test -- --tag vendor_sweep") touch "$rendezvous/vendor_sweep" ;;
    "test -- --tag item_sweep") touch "$rendezvous/item_sweep" ;;
    "test -- --tag quest_walk") touch "$rendezvous/quest_walk" ;;
    "test -- --workers "*) await glinter table_generator squirrel world_data real_process real_tables spell_sweep vendor_sweep item_sweep quest_walk ;;
  esac
fi
case "$1" in
  format)
    [ -n "$PLANT_FORMAT_SECONDS" ] && sleep "$PLANT_FORMAT_SECONDS"
    # PLANT_FORMAT_BURN_SECONDS: uses a CPU for that many whole seconds (a fraction after them is
    # ignored and only marks the run's process by its command line, as the sleeps' does).
    [ -n "$PLANT_FORMAT_BURN_SECONDS" ] && bash -c 'n=${0##* }; end=$((SECONDS + ${n%%.*})); while [ $SECONDS -lt $end ]; do :; done' "sleep $PLANT_FORMAT_BURN_SECONDS"
    # PLANT_FORMAT_TRICKLE_SECONDS: for that many whole seconds, uses 10 hundredths of a second
    # of CPU in each second (it spins until its own CPU clock has moved by that much).
    [ -n "$PLANT_FORMAT_TRICKLE_SECONDS" ] && "$PLANT_REAL_PYTHON" -c 'import sys, time
for _ in range(int(sys.argv[1])):
    start = time.process_time()
    while time.process_time() - start < 0.1:
        pass
    time.sleep(0.9)' "$PLANT_FORMAT_TRICKLE_SECONDS"
    [ -n "$PLANT_FORMAT_KILLS_PARENT" ] && kill -9 "$PPID"
    if grep -rq PLANTED_FORMAT_ERROR src test dev 2>/dev/null; then
      echo "planted format error"
      exit 1
    fi
    exit 0
    ;;
  build) exit 0 ;;
  run)
    case "$3" in
      glinter)
        [ -n "$PLANT_GLINTER_SECONDS" ] && sleep "$PLANT_GLINTER_SECONDS"
        # PLANT_GLINTER_OUTPUT: lines glinter prints, as its reporter does
        # (`file:line: [warning] rule: message`); PLANT_GLINTER_FAILS: glinter's own status is 1.
        [ -n "$PLANT_GLINTER_OUTPUT" ] && printf '%%s\n' "$PLANT_GLINTER_OUTPUT"
        [ -n "$PLANT_GLINTER_FAILS" ] && exit 1
        ;;
    esac
    case "$3" in
      tools/table_generator)
        [ -n "$PLANT_GENERATOR_FAILS" ] && { echo "planted: a generated file differs from what the generator writes"; exit 1; }
        ;;
    esac
    case "$3" in
      %(not_tests)s) exit 0 ;;
    esac
    ;;
esac
if [ "$1" = test ]; then
  case "$*" in
    *"--tag bot_measure_exile"*) echo "dots.bot_measure_exile table	planted row" ;;
    *"--tag bot_measure_dominion"*) echo "dots.bot_measure_dominion table	planted row" ;;
    *"--tag spell_sweep"*) echo "dots.spell_sweep table	planted row" ;;
    *"--tag vendor_sweep"*) echo "dots.vendor_sweep table	planted row" ;;
    *"--tag item_sweep"*) echo "dots.item_sweep table	planted row" ;;
    *"--tag quest_walk"*) echo "dots.quest_walk table	planted row" ;;
  esac
  case "$*" in
    *"--tag serial"*) echo "Seed: 222" ;;
    *) echo "Seed: 111" ;;
  esac
  echo "$as $args peak_file=${GENESIS_LITERAL_PEAK_FILE:+given}" >>"$PLANT_LOG.peak"
  # unitest's last line: the count of the tests that passed (PLANT_PASSED_FIRST for the run
  # with no tag, PLANT_PASSED_SERIAL for the serial run), and the skipped ones.
  case "$*" in
    *"--tag serial"*) passed=${PLANT_PASSED_SERIAL:-3} ;;
    *"--tag gaps"*) passed=${PLANT_PASSED_GAPS:-1} ;;
    *"--tag code_rule"*) passed=${PLANT_PASSED_CODE_RULE:-1} ;;
    *"--tag registry"*) passed=${PLANT_PASSED_REGISTRY:-1} ;;
    *"--tag bot_measure"*) passed=${PLANT_PASSED_BOT_MEASURE:-1} ;;
    *"--tag real_process"*) passed=${PLANT_PASSED_REAL_PROCESS:-1} ;;
    *"--tag"*) passed=1 ;;
    *) passed=${PLANT_PASSED_FIRST:-12} ;;
  esac
  [ "$name" != rerun ] || passed=1
  if [ "$passed" = 0 ]; then
    echo "0 passed, no failures, 4 skipped"
  else
    echo "$passed passed, no failures"
  fi
  # The run keeps the literal allocator's highest carriers size in the file it is
  # given, as test/genesis_prime_test.gleam does; PLANT_LITERAL_PEAK is that many
  # bytes, and "none" writes no file.
  # PLANT_<TAG>_LITERAL_PEAK (PLANT_WORLD_DATA_LITERAL_PEAK) is the same for the run of
  # that tag alone.
  peak="${PLANT_LITERAL_PEAK:-100000000}"
  case "$*" in
    *"--tag "*)
      arguments="$*"
      tag=$(echo "${arguments##*--tag }" | cut -d' ' -f1 | tr a-z A-Z)
      peak=$(printenv "PLANT_${tag}_LITERAL_PEAK" || echo "$peak")
      ;;
  esac
  [ "$name" != rerun ] || peak="${PLANT_RERUN_LITERAL_PEAK:-$peak}"
  if [ -n "$GENESIS_LITERAL_PEAK_FILE" ] && [ "$peak" != none ]; then
    echo "$peak" >"$GENESIS_LITERAL_PEAK_FILE"
  fi
fi
if [ "$plain" = "test -- --tag client_rows" ] && [ -n "$PLANT_CLIENT_ROWS_FAILS" ]; then
  echo "planted stale client rows"
  exit 1
fi
# PLANT_LISTED_TESTS lists tests as test/tools/test_progress.gleam does, in the file the run is
# given (GENESIS_TEST_PROGRESS_FILE): one that began 7 seconds ago and ended, one that
# began 5 seconds ago and has not ended; with "ended" only the first.
if [ "$1" = test ] && [ -n "$PLANT_LISTED_TESTS" ] && [ -n "$GENESIS_TEST_PROGRESS_FILE" ]; then
  now=$(date +%%s)
  printf 'start 1.1 %%s planted_test:one_that_ended_test\nend 1.1\n' $((now - 7)) >>"$GENESIS_TEST_PROGRESS_FILE"
  [ "$PLANT_LISTED_TESTS" = ended ] || printf 'start 1.2 %%s planted_test:one_that_hung_test\n' $((now - 5)) >>"$GENESIS_TEST_PROGRESS_FILE"
fi
# The own times planted for a run go to the file it is given (GENESIS_TEST_TIME_FILE), as
# test/tools/owned_test.gleam writes them.
if [ "$1" = test ] && [ -n "$GENESIS_TEST_TIME_FILE" ] && [ -f "$PLANT_LOG.times.$name" ]; then
  cat "$PLANT_LOG.times.$name" >>"$GENESIS_TEST_TIME_FILE"
fi
# A run given --json-report PATH writes the report planted for it, as unitest writes its report
# when the run ends; PLANT_DIES_BEFORE_REPORT: the run ends with status 1 and writes none.
if [ "$1" = test ] && [ -n "$report" ]; then
  [ -n "$PLANT_DIES_BEFORE_REPORT" ] && exit 1
  planted="$PLANT_LOG.report.$name"
  [ -f "$planted" ] && cp "$planted" "$report"
fi
# PLANT_GLEAM_TEST_ABORTS: the run dies by that signal (ABRT, as the VM does when it aborts; KILL, as the kernel does
# for a VM out of memory), after it has listed its tests.
if [ "$1" = test ] && [ -n "$PLANT_GLEAM_TEST_ABORTS" ]; then
  kill -$PLANT_GLEAM_TEST_ABORTS $$
  sleep 5
fi
# PLANT_DIES_AS_THE_CHECK_STOPS: the run hangs until the check has left its reason to stop, then dies
# by signal 15 before the check's own signal reaches the shell that started it, as when the check's
# signal reaches the VM first.
if [ "$1" = test ] && [ -n "$PLANT_DIES_AS_THE_CHECK_STOPS" ] && [ -n "$GENESIS_TEST_PROGRESS_FILE" ]; then
  while [ ! -f "$(dirname "$GENESIS_TEST_PROGRESS_FILE")/hung.reason" ]; do sleep 0.05; done
  kill -TERM $$
fi
if [ "$1" = test ] && [ -n "$PLANT_GLEAM_TEST_SECONDS" ]; then
  sleep "$PLANT_GLEAM_TEST_SECONDS"
fi
# A run with no --tag runs every test not skipped; a tagged run runs the tests of its tag.
runs_tag() {
  tag=$1
  shift
  [ "$1" = test ] || return 1
  case "$*" in
    *"--tag $tag"*) return 0 ;;
    *"--tag"*) return 1 ;;
  esac
  return 0
}
if runs_tag registry "$@" && grep -rq PLANTED_REGISTRY_FAILURE test 2>/dev/null; then
  echo "planted registry test failure"
  exit 1
fi
if runs_tag gaps "$@" && grep -rq PLANTED_GAP_FAILURE test 2>/dev/null; then
  echo "planted gap test failure"
  exit 1
fi
if runs_tag code_rule "$@" && grep -rq PLANTED_BREACH test/code_rule 2>/dev/null; then
  echo "planted code-rule breach"
  exit 1
fi
exit 0
""" % {"not_tests": "|".join(NOT_TEST_RUNS)}

PSQL_STUB = """#!/bin/sh
echo "psql $*" >>"$PLANT_LOG"
case "$*" in
  *"drop database"*)
    [ -n "$PLANT_PSQL_DROP_SECONDS" ] && sleep "$PLANT_PSQL_DROP_SECONDS"
    ;;
  *"create database"*)
    [ -n "$PLANT_PSQL_CREATE_SECONDS" ] && sleep "$PLANT_PSQL_CREATE_SECONDS"
    [ -n "$PLANT_PSQL_CREATE_FAILS" ] && exit 1
    ;;
  *"to_regclass"*) echo f ;;
  *"count(*)"*) echo 0 ;;
esac
exit 0
"""

ERL_STUB = """#!/bin/sh
echo "erl $*" >>"$PLANT_LOG.erl"
module=
while [ $# -gt 0 ]; do
  case "$1" in
    -eval) module=$2; shift 2 ;;
    -extra) shift; break ;;
    *) shift ;;
  esac
done
module=${module#*:run(}
module=$(echo "${module%%)*}" | tr @ /)
if [ "$module" = genesis_prime_test ]; then
  if [ $# -gt 0 ]; then set -- test -- "$@"; else set -- test; fi
else
  set -- run -m "$module" "$@"
fi
PLANT_AS=built exec "$(dirname "$0")/gleam" "$@"
"""

PYTHON_STUB = """#!/bin/sh
echo "python3.13 $*" >>"$PLANT_LOG"
case "$*" in
  *check_facts.py*)
    grep -rq PLANTED_FACT_ERROR .claude/skills/decoding-the-client/references 2>/dev/null && { echo "planted fact-file error"; exit 1; }
    grep -rq PLANTED_FACT_FORM .claude/skills/decoding-the-client/references 2>/dev/null && echo "check WARNING: rule fact_checker_form: planted: statement holds a struct offset"
    exit 0 ;;
  *client_files.py*) [ -n "$PLANT_TOKENS_STALE" ] && exit 1; exit 0 ;;
esac
exec "$PLANT_REAL_PYTHON" "$@"
"""

SETUP_CHECK_STUB = """#!/bin/sh
[ -n "$PLANT_SETUP_SECONDS" ] && sleep "$PLANT_SETUP_SECONDS"
if [ -n "$PLANT_SETUP_FAILS" ]; then
  echo "planted setup check failure"
  exit 1
fi
echo "setup check passed"
exit 0
"""

INTEGRATION_TEST = '''import os
import unittest
from pathlib import Path

import check_support


class PlantedIntegrationTest(unittest.TestCase):
    @check_support.integration_only
    def test_it_ran_and_it_%(outcome)s(self):
        Path(os.environ["PLANT_MARKER"]).write_text("ran")
        %(body)s
'''


def executable(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    path.chmod(path.stat().st_mode | stat.S_IXUSR)


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class PlantedCheckCase(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="genesis-check-script-")
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.repository = self.root / "repository"
        self.log = self.root / "commands.log"
        self.marker = self.root / "integration-ran"
        self.log.write_text("")
        self.settled = False
        self.plant_repository()

    def plant_repository(self) -> None:
        repository = self.repository
        repository.mkdir()
        shutil.copyfile(CHECK, repository / "check")
        (repository / "check").chmod(0o755)
        (repository / "scripts" / "setup").mkdir(parents=True)
        shutil.copyfile(HERE / "environment.sh", repository / "scripts" / "setup" / "environment.sh")
        shutil.copyfile(HERE / "sha256.sh", repository / "scripts" / "setup" / "sha256.sh")
        shutil.copyfile(REPOSITORY / ".tool-versions", repository / ".tool-versions")
        executable(repository / "setup-check", SETUP_CHECK_STUB)
        (repository / "priv" / "migrations").mkdir(parents=True)
        (repository / "priv" / "places").mkdir()
        # The script refuses to run without the folder, which a clone holds only with a file in it.
        (repository / "priv" / "places" / ".gitkeep").write_text("")
        for folder in ("src", "dev", "test/code_rule"):
            (repository / folder).mkdir(parents=True)
        # The real script, which the migrations part runs; the planted psql answers its questions.
        for script in ("data/apply_migrations.sh", "workflow/rule_fire.sh"):
            (repository / "scripts" / script).parent.mkdir(parents=True, exist_ok=True)
            executable(repository / "scripts" / script, (REPOSITORY / "scripts" / script).read_text())
        (repository / "test" / "code_rule" / "planted_test.gleam").write_text('// a code-rule test, which names the tags "gaps" and "code_rule"\n')
        scripts = repository / SCRIPTS
        scripts.mkdir(parents=True)
        for name in ("check_support.py", "query_client.py", "ghidra_env.py", "formulas_by_hand.py"):
            shutil.copyfile(REPOSITORY / SCRIPTS / name, scripts / name)
        live_scripts = repository / LIVE_SCRIPTS
        live_scripts.mkdir(parents=True)
        (live_scripts / "test_planted_live.py").write_text(
            "import unittest\n\n\nclass Planted(unittest.TestCase):\n    def test_passes(self):\n        pass\n"
        )
        self.plant_integration_test(fails=False)
        # One module of the quick set of Python tests, which ./check fast runs.
        (repository / "scripts" / "setup" / PLANTED_QUICK_MODULE).write_text(
            "import unittest\n\n\nclass Planted(unittest.TestCase):\n    def test_passes(self):\n        pass\n"
        )
        tools = self.root / "tools"
        executable(tools / "gleam", GLEAM_STUB)
        executable(tools / "erl", ERL_STUB)
        for package in ("alpha", "beta"):
            (repository / "build" / "dev" / "erlang" / package / "ebin").mkdir(parents=True)
        executable(tools / "psql", PSQL_STUB)
        executable(tools / "python3.13", PYTHON_STUB)

    def git(self, *arguments: str) -> str:
        done = subprocess.run(
            ["git", "-c", "user.name=Planted", "-c", "user.email=planted@example.invalid", *arguments],
            cwd=self.repository, capture_output=True, text=True, check=True,
        )
        return done.stdout.strip()

    def settle(self) -> None:
        """Commits what is planted as `main`, and moves to a branch `feature` of it.
        Done once, before the first run, so a test may plant first."""
        if self.settled:
            return
        self.settled = True
        (self.repository / ".gitignore").write_text("__pycache__/\n")
        self.git("init", "-q", "-b", "main")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "planted repository")
        self.git("checkout", "-q", "-b", "feature")

    def commit_change(self, path: str) -> None:
        """A commit on the branch that changes the file at path (from the repository's folder)."""
        self.settle()
        with open(self.repository / path, "a") as changed:
            changed.write("\n# changed on the branch\n")
        self.git("commit", "-q", "-am", "change %s" % path)

    def plant_integration_test(self, fails: bool) -> None:
        test = INTEGRATION_TEST % {
            "outcome": "fails" if fails else "passes",
            "body": 'self.fail("planted integration failure")' if fails else "pass",
        }
        (self.repository / SCRIPTS / "test_planted_integration.py").write_text(test)

    def run_check(
        self, *arguments: str, client: bool = False, timeout: float = 120, **settings: str
    ) -> subprocess.CompletedProcess:
        """Runs the planted repository's ./check in a session of its own. `client`
        leaves GENESIS_NO_CLIENT unset, as on a machine with the client; `settings`
        are more variables. A check that has not ended after `timeout` seconds
        fails the test, and its whole session is killed."""
        self.settle()
        home = self.root / "home"
        home.mkdir(exist_ok=True)
        env = {
            "PATH": "%s:/usr/bin:/bin:/usr/sbin:/sbin" % (self.root / "tools"),
            "HOME": str(home),
            "GENESIS_HOME": str(home / ".genesis-prime"),
            "PLANT_LOG": str(self.log),
            "PLANT_MARKER": str(self.marker),
            "PLANT_REAL_PYTHON": PYTHON,
            "GENESIS_RULE_FIRE_LOG": str(self.root / "rule_fires.log"),
            # One second, so a planted sleep that hangs is stopped at three times the budget
            # and not 120 s later; no test reads the default window.
            "GENESIS_CHECK_IDLE_SECONDS": "1",
        }
        if not client:
            env["GENESIS_NO_CLIENT"] = "1"
        env.update(settings)
        process = subprocess.Popen(
            [str(self.repository / "check"), *arguments],
            cwd=self.repository,
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            start_new_session=True,
        )
        try:
            stdout, stderr = process.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.communicate()
            self.fail("the check had not ended after %s seconds" % timeout)
        return subprocess.CompletedProcess(process.args, process.returncode, stdout, stderr)

    def side_log(self, suffix: str) -> str:
        """A stub's side log, empty when it wrote none: `environment` holds the gleam
        commands with the value of GENESIS_TEST_SKIP_SERIAL each saw, `peak` the test
        commands with whether each was given the literal peak file, `erl` the
        command line of each start of the built code, as the erl stub saw it, `shard` the
        GENESIS_TEST_SHARD each command was given, `report_path` the path each run was given
        for its report, `limit` each command a part's own `--timeout`
        (other than 60000) was given, `url` the DATABASE_URL of each command that had one, and
        `whole_data` each command given the whole-data switch."""
        path = Path(str(self.log) + "." + suffix)
        return path.read_text() if path.exists() else ""

    def commands(self) -> list[str]:
        return [line for line in self.log.read_text().splitlines() if line.strip()]

    @staticmethod
    def output(done: subprocess.CompletedProcess) -> str:
        return done.stdout + done.stderr

    def failed_line(self, output: str) -> str:
        """The line `check FAILED: a, b` that names the failed parts."""
        lines = [line for line in output.splitlines() if line.startswith("check FAILED")]
        self.assertEqual(len(lines), 1, "one summary line names the failed parts:\n" + output)
        return lines[0]


@dataclass
class Run:
    """What one planted run of ./check left: its result, the commands the stubs saw,
    how long it took, whether the planted integration test ran, and what of the
    planted hang was still running when it ended."""

    done: subprocess.CompletedProcess
    commands: list[str]
    environment: str
    peak: str
    erl: str
    took: float
    marker_ran: bool
    hang: str
    left_running: list[str]
    shard: str
    url: str
    report_paths: str
    limits: str
    whole_data: str

    @property
    def output(self) -> str:
        return self.done.stdout + self.done.stderr


_runs: dict[str, Run] = {}


def hang_pattern(seconds: str) -> str:
    return "sleep %s" % seconds.replace(".", "\\.")


def shared_run(key: str, *arguments: str, client: bool = False, prepare=None, hang=None, timeout: float = 120, **settings: str) -> Run:
    """Runs a planted check once for the whole file, whichever test asks first.
    `prepare(case)` plants before the run; `hang(seconds)` gives settings that make
    something sleep for 600 seconds and a fraction that is unique to the run, so
    `pgrep -f` finds exactly the processes the run planted."""
    if key in _runs:
        return _runs[key]
    case = PlantedCheckCase("setUp")
    case.setUp()
    seconds = ""
    try:
        if prepare:
            prepare(case)
        if hang:
            seconds = "600.%d" % (time.time_ns() % 1_000_000_000)
            settings = {**settings, **hang(seconds)}
        started = time.monotonic()
        done = case.run_check(*arguments, client=client, timeout=timeout, **settings)
        took = time.monotonic() - started
        left = subprocess.run(["pgrep", "-f", hang_pattern(seconds)], capture_output=True, text=True).stdout.split() if seconds else []
        run = Run(
            done, case.commands(), case.side_log("environment"), case.side_log("peak"), case.side_log("erl"), took,
            case.marker.exists(), seconds, left,
            case.side_log("shard"), case.side_log("url"), case.side_log("report_path"),
            case.side_log("limit"), case.side_log("whole_data"),
        )
    finally:
        if seconds:
            subprocess.run(["pkill", "-f", hang_pattern(seconds)])
        case.doCleanups()
    _runs[key] = run
    return run


def failed_line(testcase: unittest.TestCase, output: str) -> str:
    """The line `check FAILED: a, b` that names the failed parts."""
    lines = [line for line in output.splitlines() if line.startswith("check FAILED")]
    testcase.assertEqual(len(lines), 1, "one summary line names the failed parts:\n" + output)
    return lines[0]


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class ControlTest(unittest.TestCase):
    """The planted repository passes when nothing is planted, so a failure in the
    tests below is the thing planted."""

    def test_the_full_check_of_a_planted_repository_with_nothing_wrong_passes(self):
        run = shared_run("full")
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertIn("check passed", run.done.stdout)

    def test_the_fast_check_of_a_planted_repository_with_nothing_wrong_passes(self):
        run = shared_run("fast", "fast")
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertIn("check passed", run.done.stdout)

    def test_an_argument_other_than_fast_is_refused_with_the_usage_and_runs_nothing(self):
        for arguments in (("everything",), ("part",)):
            with self.subTest(arguments=arguments):
                run = shared_run("usage-" + "-".join(arguments), *arguments)
                self.assertNotEqual(run.done.returncode, 0)
                self.assertIn("usage", run.output.lower())
                self.assertEqual(run.commands, [])


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class PartThatNeverRanTest(unittest.TestCase):
    """A part that ends without writing its status fails the check.
    The planted format part's own shell ends before the check can write its status;
    every other part writes its own."""

    def run_it(self) -> Run:
        return shared_run("never-wrote", "fast", PLANT_FORMAT_KILLS_PARENT="1")

    def test_a_part_that_ends_without_writing_its_status_is_reported_as_failed_by_name(self):
        run = self.run_it()
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertNotRegex(run.output, r"(?m)^check passed")
        self.assertRegex(failed_line(self, run.output), r"\bformat\b")
        part_line = next(line for line in run.output.splitlines() if line.strip().startswith("format"))
        self.assertIn("FAILED", part_line, "the part's own line says it failed: " + part_line)

    def test_the_parts_that_did_write_their_status_are_not_named_failed(self):
        failed = failed_line(self, self.run_it().output)
        for part in ("gleam-build", "glinter", "fact-checker"):
            with self.subTest(part=part):
                self.assertNotRegex(failed, r"\b%s\b" % re.escape(part))


WARNING = re.compile(r"(?m)^check WARNING: over its budget, wall time (\d+)s, budget (\d+)s$")


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class BudgetTest(unittest.TestCase):
    """The budget is a target: a run that ends over its budget but within three
    times it passes, with a warning line that names its wall time and its budget.

    The tests set the budget to 3 seconds (GENESIS_CHECK_FAST_BUDGET_SECONDS for
    `./check fast`, GENESIS_CHECK_BUDGET_SECONDS for the full check, which share
    the code) and plant 4 seconds of delay. A planted sleep never ends early, so the
    run is over its budget by construction; the rest of the run (a few instant stubs)
    adds well under the 5 seconds between the delay and the hang limit at 9, which
    is the margin a loaded machine needs. The budgets the check has when none is set
    are the measured ones, below."""

    # The slowest of 3 full checks on the idle development Mac, with the parts beside
    # each other and 2 test workers, was 125 s, times 1.25, rounded up; the fast
    # check's budget, 35 s, was set when glinter was its longest part; with 2 test
    # workers in each tag part, three warm runs on 2026-12-15 took 36, 38 and 26 s; with the
    # registry tests, generated-tables and the quick Python set added, three warm runs on
    # 2026-12-17 took 49, 39 and 41 s: 49 times 1.25, rounded up (the header of ./check says so).
    FULL_BUDGET = 157
    FAST_BUDGET = 62

    def test_the_budgets_the_check_has_when_none_is_set_are_the_measured_ones(self):
        for name, args, budget in (("full", (), self.FULL_BUDGET), ("fast", ("fast",), self.FAST_BUDGET)):
            with self.subTest(check=name):
                run = shared_run(name, *args)
                self.assertRegex(run.output, r"(?m)^check passed.*, budget %ds$" % budget)

    def test_the_budget_numbers_of_the_header_are_the_ones_the_script_sets(self):
        header = header_text().replace("\n#", "")
        script = CHECK.read_text()
        assigned = {}
        for name in ("budget", "fast_budget"):
            found = re.findall(r"(?m)^%s=\$\{GENESIS_CHECK_\w+:-(\d+)\}$" % name, script)
            self.assertEqual(len(found), 1, name)
            assigned[name] = int(found[0])
        caps = re.findall(r"(?m)^wall_cap=\$\{GENESIS_CHECK_WALL_CAP_SECONDS:-\$\(\((\d+) \* budget\)\)\}$", script)
        self.assertEqual(len(caps), 1)
        times = int(caps[0])
        self.assertEqual(re.findall(r"GENESIS_CHECK_BUDGET_SECONDS \(default (\d+);", header), [str(assigned["budget"])])
        self.assertEqual(re.findall(r"so the budget (\d+) s", header), [str(assigned["fast_budget"])])
        self.assertEqual(
            re.findall(r"cap is (\d+) times the budget, (\d+) s for the full check and (\d+) s for \./check fast", header),
            [(str(times), str(times * assigned["budget"]), str(times * assigned["fast_budget"]))],
        )
        self.assertEqual((self.FULL_BUDGET, self.FAST_BUDGET), (assigned["budget"], assigned["fast_budget"]))

    def assert_passed_with_the_warning(self, run: Run, budget: int) -> None:
        output = run.output
        self.assertEqual(run.done.returncode, 0, output)
        self.assertRegex(output, r"(?m)^check passed")
        warnings = WARNING.findall(output)
        self.assertEqual(len(warnings), 1, "one warning line names the wall time and the budget:\n" + output)
        wall_time, printed_budget = map(int, warnings[0])
        self.assertEqual(printed_budget, budget, "the warning names the budget")
        self.assertGreater(wall_time, budget, "the warning names a wall time over the budget")
        self.assertLess(wall_time, 3 * budget, "the run ended before three times its budget")
        self.assertNotIn("check FAILED", output)
        self.assertNotIn("hung", output)

    def test_a_slow_part_takes_the_check_over_its_budget_and_it_passes_with_a_warning(self):
        run = shared_run("slow-part", "fast", GENESIS_CHECK_FAST_BUDGET_SECONDS="3", PLANT_FORMAT_SECONDS="4")
        self.assert_passed_with_the_warning(run, budget=3)

    def test_the_full_check_over_its_budget_passes_with_a_warning(self):
        run = shared_run("slow-part-full", GENESIS_CHECK_BUDGET_SECONDS="3", PLANT_FORMAT_SECONDS="4")
        self.assert_passed_with_the_warning(run, budget=3)

    def test_the_time_of_the_setup_check_counts_towards_the_budget(self):
        # Every part is instant; only ./setup-check is slow.
        run = shared_run("slow-setup", "fast", GENESIS_CHECK_FAST_BUDGET_SECONDS="3", PLANT_SETUP_SECONDS="4")
        self.assert_passed_with_the_warning(run, budget=3)

    @staticmethod
    def quick_polls(case: PlantedCheckCase) -> None:
        """Plants a `sleep` that returns at once for the 0.2 second poll of a part's
        status, so a cap on the number of polls, which the check once had, would run
        out in a few seconds. Any other sleep is the real one."""
        executable(case.root / "tools" / "sleep", '#!/bin/sh\ncase "$1" in 0.2) exit 0 ;; esac\nexec /bin/sleep "$@"\n')

    def test_squirrel_waits_for_a_slow_migrations_part_and_still_runs(self):
        # The migrations part takes 8 s, 7 s under the hang limit of 15 (3 times the budget
        # of 5), and the polls are quick: squirrel runs when the part ends, however many
        # polls that took.
        run = shared_run(
            "slow-migrations", prepare=self.quick_polls, timeout=40,
            GENESIS_CHECK_BUDGET_SECONDS="5", PLANT_PSQL_CREATE_SECONDS="8",
        )
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertIn("built run -m squirrel check", run.commands)
        self.assertRegex(run.output, r"(?m)^  squirrel +ok\b")

    def test_squirrel_is_skipped_when_the_migrations_part_fails(self):
        run = shared_run("failing-migrations", prepare=self.quick_polls, PLANT_PSQL_CREATE_FAILS="1")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bmigrations\b")
        self.assertNotIn("built run -m squirrel check", run.commands)
        self.assertRegex(run.output, r"(?m)^  squirrel +skipped \(a part it needs failed: migrations\)")

    def test_a_part_run_over_its_budget_passes_with_the_warning(self):
        run = shared_run("slow-part-run", "part", "format", GENESIS_CHECK_BUDGET_SECONDS="3", PLANT_FORMAT_SECONDS="4")
        self.assert_passed_with_the_warning(run, budget=3)

    def test_a_check_inside_its_budget_passes_without_a_warning(self):
        run = shared_run("in-budget", "fast", GENESIS_CHECK_FAST_BUDGET_SECONDS="30", PLANT_FORMAT_SECONDS="1")
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.output, r"(?m)^check passed, wall time \d+s, budget 30s$")
        self.assertNotIn("WARNING", run.output)
        self.assertNotIn("over its budget", run.output)


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class HungPartTest(unittest.TestCase):
    """A run past three times its budget is hung when its process tree has used no CPU
    for the idle window, or when it reaches the wall cap whatever it does: a part that
    hangs, or a setup check that does, is stopped then, with everything it started, and
    the check fails naming it.

    A hang is a planted `sleep` of 600 seconds and a fraction unique to the run. The
    budget is 2 seconds and run_check's idle window is 1 second, so the hang is ended
    at 6, three times the budget."""

    BUDGET = 2

    def assert_stopped_as_hung(self, run: Run, part: str | None, budget: int = BUDGET) -> None:
        output = run.output
        self.assertNotEqual(run.done.returncode, 0, output)
        # That the hang was stopped is shown by the run having ended inside shared_run's
        # timeout, far below the planted 600 s sleep (run_check fails the test naming the
        # check that had not ended), by the failure naming the hang, and by nothing of
        # the sleep left running. There is no upper bound on the run's time: run.took
        # also counts the harness planting the repository before the check starts, and
        # the check stopping and cleaning up after its deadline (the 1 s grace, the
        # drop's 30 polls of `sleep 0.1`), which a loaded machine lengthens, so an upper
        # bound would measure the machine.
        line = failed_line(self, output)
        self.assertRegex(line, r"hung, still running at three times its budget of %ds" % budget)
        self.assertNotRegex(output, r"(?m)^check passed")
        if part:
            self.assertRegex(line, r"^check FAILED: %s hung" % re.escape(part), "the hung part is named")
            part_line = next(line for line in output.splitlines() if line.strip().startswith(part))
            self.assertIn("FAILED", part_line)
            self.assertIn("hung", part_line)
        else:
            self.assertRegex(line, r"^check FAILED: the setup check hung")
        wall = re.search(r"wall time (\d+)s, budget %ds" % budget, output)
        self.assertTrue(wall, "the check prints its wall time and budget")
        # The check's own clock: the watchdog fires no earlier than three times the budget.
        self.assertGreaterEqual(int(wall.group(1)), 3 * budget, "the check was stopped before three times its budget")
        self.assertEqual(run.left_running, [], "the planted sleep is still running")

    def part_and_drop(self) -> Run:
        # Postgres stops answering as well: the psql that drops the database at the
        # end would wait for ever.
        return shared_run(
            "hung-part-and-drop",
            hang=lambda seconds: dict(PLANT_FORMAT_SECONDS=seconds, PLANT_PSQL_DROP_SECONDS=seconds),
            timeout=40,
            GENESIS_CHECK_BUDGET_SECONDS=str(self.BUDGET),
        )

    def test_a_part_that_hangs_is_stopped_at_three_times_the_budget_and_named(self):
        run = self.part_and_drop()
        self.assert_stopped_as_hung(run, "format")
        self.assertNotIn("WARNING", run.output, "a hung run is failed, not warned")

    def test_ci_only_checks_are_stopped_as_hung_like_any_part(self):
        paths = ("test/planted_changed_test.gleam",)
        run = shared_run(
            "hung-ci-only", "ci-only", "main", client=True, prepare=plant_ci_only(*paths, existing=paths),
            hang=lambda seconds: dict(PLANT_GLEAM_TEST_SECONDS=seconds), timeout=40,
            GENESIS_CHECK_CI_ONLY_BUDGET_SECONDS=str(self.BUDGET),
        )
        self.assert_stopped_as_hung(run, "changed-tests")

    def test_a_part_that_keeps_using_cpu_past_three_times_its_budget_ends_and_passes(self):
        # Budget 2, so a part with no CPU use would be stopped at 6 s; this one burns CPU for 9.
        run = shared_run(
            "burning-part", "fast", PLANT_FORMAT_BURN_SECONDS="9", timeout=40,
            GENESIS_CHECK_FAST_BUDGET_SECONDS=str(self.BUDGET), GENESIS_CHECK_IDLE_SECONDS="3", GENESIS_CHECK_WALL_CAP_SECONDS="30",
        )
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.output, r"(?m)^check passed")
        self.assertRegex(run.output, r"check WARNING: over its budget, wall time \d+s, budget %ds" % self.BUDGET)
        self.assertNotIn("hung", run.output)
        self.assertNotIn("check FAILED", run.output)

    def test_a_part_that_uses_no_cpu_for_the_idle_window_is_stopped_as_hung(self):
        # Budget 1: three times it is 3 s, and the idle window is 6 s, so the stop is by the window.
        run = shared_run(
            "idle-part", "fast", hang=lambda seconds: dict(PLANT_FORMAT_SECONDS=seconds), timeout=40,
            GENESIS_CHECK_FAST_BUDGET_SECONDS="1", GENESIS_CHECK_IDLE_SECONDS="6", GENESIS_CHECK_WALL_CAP_SECONDS="30",
        )
        self.assert_stopped_as_hung(run, "format", budget=1)
        wall = int(re.search(r"wall time (\d+)s", run.output).group(1))
        self.assertGreaterEqual(wall, 6, "the part was stopped before it had been idle for the window")

    def test_a_part_using_a_little_cpu_each_second_is_busy_by_what_it_uses_over_the_window(self):
        # 10 hundredths a second is under the noise of 30 in each sample, but 30 in three seconds,
        # so the tree is not idle for the window of 5 s; it would be if each sample were compared
        # with the one before. Budget 2, so a tree idle since the start is stopped at 6 s; the
        # part runs 9.
        run = shared_run(
            "trickling-part", "fast", PLANT_FORMAT_TRICKLE_SECONDS="9", timeout=40,
            GENESIS_CHECK_FAST_BUDGET_SECONDS=str(self.BUDGET), GENESIS_CHECK_IDLE_SECONDS="5",
            GENESIS_CHECK_CPU_NOISE_HUNDREDTHS="30", GENESIS_CHECK_WALL_CAP_SECONDS="30",
        )
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertNotIn("hung", run.output)

    def test_a_part_still_running_at_the_wall_cap_is_stopped_as_hung(self):
        # The part burns CPU until it is stopped; the cap is 8 s, 4 times the budget of 2.
        run = shared_run(
            "capped-part", "fast", hang=lambda seconds: dict(PLANT_FORMAT_BURN_SECONDS=seconds), timeout=40,
            GENESIS_CHECK_FAST_BUDGET_SECONDS=str(self.BUDGET), GENESIS_CHECK_IDLE_SECONDS="3", GENESIS_CHECK_WALL_CAP_SECONDS="8",
        )
        output = run.output
        self.assertNotEqual(run.done.returncode, 0, output)
        line = failed_line(self, output)
        self.assertRegex(line, r"^check FAILED: format hung, still running at the wall cap of 8s")
        self.assertRegex(output, r"(?m)^  format +FAILED +hung")
        wall = int(re.search(r"wall time (\d+)s", output).group(1))
        self.assertGreaterEqual(wall, 8, "the part was stopped before the wall cap")
        self.assertEqual(run.left_running, [], "the planted burn is still running")

    def test_the_parts_that_ended_are_not_named_hung(self):
        failed = failed_line(self, self.part_and_drop().output)
        self.assertNotRegex(failed, r"gleam-build|glinter|gleam-test|migrations")

    def test_the_database_is_dropped_when_a_hang_stops_the_check(self):
        self.assertTrue(any("drop database" in command for command in self.part_and_drop().commands))

    def test_a_gleam_run_that_hangs_is_stopped_with_what_it_started(self):
        # The sleep is a grandchild of the check: its subshell runs `gleam`, which runs it.
        run = shared_run(
            "hung-gleam", "fast", hang=lambda seconds: dict(PLANT_GLINTER_SECONDS=seconds), timeout=40,
            GENESIS_CHECK_FAST_BUDGET_SECONDS=str(self.BUDGET),
        )
        self.assert_stopped_as_hung(run, "glinter")

    def hung_test_run(self, listed: str | None) -> Run:
        """The first test run hangs after listing tests (`listed`: "ended" lists one that
        ended and one that did not, "ended" alone one that ended, none lists nothing)."""
        settings = dict(GENESIS_CHECK_BUDGET_SECONDS=str(self.BUDGET))
        if listed:
            settings["PLANT_LISTED_TESTS"] = listed
        return shared_run(
            "hung-test-run-%s" % listed, hang=lambda seconds: dict(PLANT_GLEAM_TEST_SECONDS=seconds),
            timeout=40, **settings,
        )

    def assert_test_run_hung(self, run: Run) -> None:
        """The check failed, and the gleam-test part's line says it hung. (The summary
        line also names the literal-area part, which never started: it follows the tests.)"""
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"gleam-test, real-process, bot-measure-exile, bot-measure-dominion hung, still running at three times its budget of %ds" % self.BUDGET)
        part_line = next(line for line in run.output.splitlines() if line.strip().startswith("gleam-test "))
        self.assertRegex(part_line, r"FAILED\s+hung")
        self.assertEqual(run.left_running, [], "the planted sleep is still running")

    def still_running_lines(self, run: Run) -> list[str]:
        return [line.strip() for line in run.output.splitlines() if "still running:" in line]

    def test_a_test_run_that_hangs_names_the_tests_that_began_and_did_not_end(self):
        run = self.hung_test_run("hung")
        self.assert_test_run_hung(run)
        lines = self.still_running_lines(run)
        # Every run of tests hangs: the first run of gleam-test, the real-process part's run and
        # each bot-measure part's run name the unfinished test, and only it.
        self.assertEqual(len(lines), 4, "only the unfinished test is named, once for each hung part:\n" + run.output)
        for line in lines:
            # The planted test began 5 seconds before the run's own list was read, and the
            # check reads it when the hang stops it, 6 seconds into the run or later.
            self.assertRegex(line, r"^still running: planted_test:one_that_hung_test \((\d+) s\)$")
            self.assertGreaterEqual(int(re.search(r"\((\d+) s\)", line).group(1)), 5)
        part_line_index = run.output.splitlines().index(next(l for l in run.output.splitlines() if l.strip().startswith("gleam-test ")))
        self.assertIn("still running:", run.output.splitlines()[part_line_index + 1], "the names follow the part's line")

    def test_a_part_whose_vm_dies_while_the_check_stops_it_is_named_once_as_hung(self):
        # The check's signal reaches what it stops in no set order: a part's shell that outlives its VM
        # for a moment says nothing and records nothing, since the summary reports the part.
        run = shared_run(
            "hung-vm-dies-first", hang=lambda seconds: dict(PLANT_GLEAM_TEST_SECONDS=seconds), timeout=40,
            PLANT_LISTED_TESTS="hung", PLANT_DIES_AS_THE_CHECK_STOPS="1",
            GENESIS_CHECK_BUDGET_SECONDS=str(self.BUDGET),
        )
        self.assert_test_run_hung(run)
        self.assertEqual(len(self.still_running_lines(run)), 4, run.output)
        self.assertNotIn("died by signal", run.output)

    def test_a_test_run_that_hangs_with_every_listed_test_ended_says_it_hung_outside_a_test(self):
        run = self.hung_test_run("ended")
        self.assert_test_run_hung(run)
        self.assertEqual(self.still_running_lines(run), ["still running: no test was running: the run hung outside a test"] * 4)

    def test_a_test_run_that_hangs_before_listing_a_test_says_none_had_started(self):
        run = self.hung_test_run(None)
        self.assert_test_run_hung(run)
        self.assertEqual(self.still_running_lines(run), ["still running: no test had started"] * 4)

    def test_a_part_that_is_not_a_test_run_is_named_without_tests(self):
        self.assertEqual(self.still_running_lines(self.part_and_drop()), [])

    def test_a_part_run_whose_part_hangs_is_stopped_at_three_times_the_budget_and_named(self):
        run = shared_run(
            "hung-part-run-glinter", "part", "glinter", hang=lambda seconds: dict(PLANT_GLINTER_SECONDS=seconds), timeout=40,
            GENESIS_CHECK_BUDGET_SECONDS=str(self.BUDGET),
        )
        self.assert_stopped_as_hung(run, "glinter")
        self.assertEqual(self.still_running_lines(run), [])
        # A shard's hang names the tests that had started and not ended, as the full check's does.
        run = shared_run(
            "hung-part-run-shard", "part", "gleam-test", "1/3", timeout=40,
            hang=lambda seconds: dict(PLANT_GLEAM_TEST_SECONDS=seconds, PLANT_LISTED_TESTS="hung"),
            GENESIS_CHECK_BUDGET_SECONDS=str(self.BUDGET),
        )
        self.assert_stopped_as_hung(run, "gleam-test")
        self.assertRegex(self.still_running_lines(run)[0], r"^still running: planted_test:one_that_hung_test \(\d+ s\)$")

    def test_a_setup_check_that_hangs_is_stopped_at_three_times_the_budget(self):
        run = shared_run(
            "hung-setup", "fast", hang=lambda seconds: dict(PLANT_SETUP_SECONDS=seconds), timeout=40,
            GENESIS_CHECK_FAST_BUDGET_SECONDS=str(self.BUDGET),
        )
        self.assert_stopped_as_hung(run, None)
        self.assertEqual(run.commands, [], "no part ran after a setup check that did not end")

    def test_a_database_drop_that_hangs_does_not_hold_a_check_that_ended_in_time(self):
        run = shared_run(
            "hung-drop-in-time", hang=lambda seconds: dict(PLANT_PSQL_DROP_SECONDS=seconds), timeout=30,
        )
        self.assertEqual(run.done.returncode, 0, run.output)
        # Ending inside the 30 s timeout, against a planted drop of 600 s and a default
        # budget far above 30 s, shows the check did not wait for the drop. A bound
        # tighter than the timeout would measure the machine's speed.
        self.assertEqual(run.left_running, [], "the planted sleep is still running")


class AbortedTestRunTest(unittest.TestCase):
    def test_a_run_the_vm_aborts_names_the_tests_it_had_started(self):
        run = shared_run(
            "aborted-test-run", timeout=40,
            PLANT_LISTED_TESTS="hung", PLANT_GLEAM_TEST_ABORTS="ABRT",
        )
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"gleam-test")
        lines = [line.strip() for line in run.output.splitlines() if "still running:" in line]
        # Each run of tests the check makes (the first, the serial one) is a VM that aborts.
        self.assertGreaterEqual(len(lines), 1, run.output)
        for line in lines:
            self.assertRegex(line, r"^still running: planted_test:one_that_hung_test \(\d+ s\)$", "only the unfinished test is named")
        self.assertIn("signal 6", run.output, "the abort is named by its signal")

    def test_a_run_the_kernel_kills_for_memory_is_named_too(self):
        run = shared_run(
            "killed-test-run", timeout=40,
            PLANT_LISTED_TESTS="hung", PLANT_GLEAM_TEST_ABORTS="KILL",
        )
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertIn("signal 9", run.output, "a death by signal 9 (status 137) is named by its signal")
        self.assertIn("still running: planted_test:one_that_hung_test", run.output)


def plant_failing_gated_test(case: PlantedCheckCase) -> None:
    case.plant_integration_test(fails=True)


def part_line(output: str, part: str) -> str:
    """The line of the summary that names the part, or an empty string."""
    return next((line for line in output.splitlines() if part in line), "")


def set_origin_main(case: PlantedCheckCase, revision: str) -> None:
    """Makes `origin/main` the planted repository's commit at `revision`, as a fetch would."""
    case.git("update-ref", "refs/remotes/origin/main", case.git("rev-parse", revision))


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class ClientSuiteTest(unittest.TestCase):
    """The client-suite part runs the client scripts' tests that need no Ghidra with
    GENESIS_INTEGRATION=0, whatever the caller exported: an exported GENESIS_INTEGRATION=1
    would open the gate of check_support.integration_only and run the Ghidra tests inside
    the client-suite part, in the usual budget."""

    def gate_holds(self, key: str, client: bool) -> Run:
        return shared_run(key, client=client, prepare=plant_failing_gated_test, GENESIS_INTEGRATION="1")

    def assert_gate_held(self, run: Run) -> None:
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertFalse(run.marker_ran, "an integration test ran inside the client-suite part")
        self.assertRegex(run.output, r"(?m)^  client-suite +ok\b")

    def test_an_exported_genesis_integration_does_not_open_the_gate_of_the_unit_suite(self):
        self.assert_gate_held(self.gate_holds("gate-no-client", client=False))

    def test_with_the_client_the_part_also_checks_the_committed_token_list(self):
        run = shared_run("tokens-on", client=True)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertIn("python3.13 -I .claude/skills/decoding-the-client/scripts/client_files.py tokens --check", run.commands)

    def test_without_the_client_the_token_list_is_not_checked(self):
        run = shared_run("full")
        self.assertFalse([c for c in run.commands if "client_files.py" in c], run.commands)

    def test_with_the_client_the_part_runs_the_client_rows_test_and_the_first_test_run_skips_it(self):
        run = shared_run("tokens-on", client=True)
        self.assertEqual(run.done.returncode, 0, run.output)
        runs = [line for line in run.environment.splitlines() if line.startswith("built test")]
        self.assertIn("built test -- --tag client_rows --json-report REPORT GENESIS_TEST_SKIP_SERIAL= GENESIS_TEST_SKIP_WORLD_DATA= GENESIS_TEST_SKIP_REAL_PROCESS= GENESIS_TEST_SKIP_BOT_MEASURE_EXILE= GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION= GENESIS_TEST_SKIP_CLIENT_ROWS= GENESIS_TEST_SKIP_REAL_TABLES= GENESIS_TEST_SKIP_SPELL_SWEEP= GENESIS_TEST_SKIP_VENDOR_SWEEP= GENESIS_TEST_SKIP_ITEM_SWEEP= GENESIS_TEST_SKIP_QUEST_WALK=", runs)
        self.assertIn("GENESIS_TEST_SKIP_CLIENT_ROWS=1", next(line for line in runs if line.startswith(FIRST_RUN)))

    def test_without_the_client_the_client_rows_test_never_starts(self):
        run = shared_run("full")
        self.assertFalse([c for c in run.commands if "--tag client_rows" in c], run.commands)

    def test_a_failing_client_rows_test_fails_the_client_suite_part_and_no_other(self):
        run = shared_run("client-rows-fails", client=True, PLANT_CLIENT_ROWS_FAILS="1")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: client-suite$")

    def test_a_stale_token_list_fails_the_client_suite_part_and_no_other(self):
        run = shared_run("tokens-stale", client=True, PLANT_TOKENS_STALE="1")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: client-suite$")


def advance_origin_main(case: PlantedCheckCase, commits: int) -> None:
    """`origin/main` gains `commits` commits that the branch `feature` lacks."""
    case.settle()
    case.git("checkout", "-q", "main")
    for _ in range(commits):
        case.commit_change(".gitignore")
    set_origin_main(case, "main")
    case.git("checkout", "-q", "feature")


def plant_branch_holding_origin_main(case: PlantedCheckCase) -> None:
    """`feature` holds the one commit `origin/main` gained, and has a commit of its own."""
    advance_origin_main(case, 1)
    case.git("merge", "-q", "main")
    case.commit_change(".gitignore")


def make_the_repository_shallow(case: PlantedCheckCase) -> None:
    """Replaces the planted repository with a clone of it that keeps one commit of each
    branch, as CI's checkout does: the commits a branch holds are no longer all reachable."""
    clone = case.root / "shallow"
    case.git("clone", "-q", "--depth", "1", "--no-single-branch", "file://%s" % case.repository, str(clone))
    shutil.move(str(case.repository), str(case.root / "full"))
    shutil.move(str(clone), str(case.repository))


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class BranchHoldsMainTest(unittest.TestCase):
    """The full check compares HEAD with `origin/main` as last fetched, first of all:
    a branch that lacks commits of it fails by part name, before any other part runs,
    and says to merge `origin/main` with the count and the tip compared. Where there
    is no `origin/main` (CI's checkout fetches only the merge ref), the part is
    skipped and says why. `./check fast` does not run it."""

    BEHIND = 2

    # The tip of origin/main in the planted repository, kept with the run that is shared.
    tips: dict[str, str] = {}

    def behind(self) -> tuple[Run, str]:
        def plant(case: PlantedCheckCase) -> None:
            advance_origin_main(case, self.BEHIND)
            self.tips["behind"] = case.git("rev-parse", "--short", "origin/main")

        run = shared_run("branch-behind-origin-main", prepare=plant)
        return run, self.tips["behind"]

    def test_a_branch_holding_every_commit_of_origin_main_passes_the_part(self):
        run = shared_run("branch-holds-origin-main", prepare=plant_branch_holding_origin_main)
        self.assertEqual(run.done.returncode, 0, run.output)
        line = part_line(run.output, "branch-current")
        self.assertRegex(line, r"\bok\b", "the part's line says it passed:\n" + run.output)
        self.assertIn("origin/main", line)

    def test_a_branch_missing_commits_of_origin_main_fails_the_check_by_name_with_the_count_and_the_tip(self):
        run, tip = self.behind()
        self.assertNotEqual(run.done.returncode, 0, run.output)
        failed = failed_line(self, run.output)
        self.assertIn("branch-current", failed)
        self.assertRegex(failed, r"\b%d commits\b" % self.BEHIND)
        self.assertIn(tip, failed, "the tip of origin/main that was compared")
        self.assertRegex(failed, r"merge origin/main")

    def test_a_branch_missing_commits_of_origin_main_fails_before_any_other_part_runs(self):
        run, _ = self.behind()
        self.assertEqual(run.commands, [], "no gleam, psql or python command ran")
        self.assertNotIn("setup check passed", run.output, "the setup check did not run")
        self.assertFalse(run.marker_ran)
        self.assertNotRegex(run.output, r"(?m)^\s+(format|gleam-build|migrations)\s+(ok|FAILED)\b", "no part was reported")

    def test_a_repository_with_no_origin_main_skips_the_part_and_says_why(self):
        run = shared_run("full")
        self.assertEqual(run.done.returncode, 0, run.output)
        line = part_line(run.output, "branch-current")
        self.assertIn("skipped", line, "the part's line says it was skipped:\n" + run.output)
        self.assertIn("no origin/main", line, "and why")

    def test_a_shallow_repository_skips_the_part_and_says_why(self):
        # The branch holds origin/main, but the clone keeps one commit of each, so a count
        # of the commits HEAD lacks would say 1.
        def plant(case: PlantedCheckCase) -> None:
            plant_branch_holding_origin_main(case)
            make_the_repository_shallow(case)

        run = shared_run("branch-shallow", prepare=plant)
        self.assertEqual(run.done.returncode, 0, run.output)
        line = part_line(run.output, "branch-current")
        self.assertIn("skipped", line, "the part's line says it was skipped:\n" + run.output)
        self.assertIn("the history is shallow, so whether HEAD holds origin/main cannot be established", line)

    def test_the_fast_check_on_a_branch_behind_origin_main_does_not_run_the_part(self):
        run = shared_run("fast-branch-behind", "fast", prepare=lambda case: advance_origin_main(case, self.BEHIND))
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertEqual(part_line(run.output, "branch-current"), "", run.output)


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class FastModeTest(unittest.TestCase):
    """`./check fast` is the format check, the build with
    warnings as errors, glinter, the runs of the tests tagged gaps, code_rule and registry,
    the generated-tables check where the client is, the quick set of Python tests and the fact
    checker, and nothing else: no other run of tests.

    The planted `gleam` stands for the tools: it fails the format check on a
    planted format error, the gap tests on a planted gap-test failure, the code-rule
    tests on a planted breach and the fact checker on a planted fact-file error.
    What these tests hold is that the fast check runs each of those and fails,
    naming the part, when one fails."""

    def test_a_planted_fact_file_error_fails_the_fast_check_naming_the_fact_checker_part(self):
        run = shared_run("fast-fact-error", "fast", prepare=lambda case: plant_fact_file_error(case))
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bfact-checker\b")

    def test_a_planted_gap_test_failure_fails_the_fast_check_naming_the_gap_tests_part(self):
        def plant(case):
            (case.repository / "test").mkdir(exist_ok=True)
            (case.repository / "test" / "planted_gaps_test.gleam").write_text("// PLANTED_GAP_FAILURE\n")

        run = shared_run("fast-gap-failure", "fast", prepare=plant)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bgap-tests\b")
        self.assertNotRegex(failed_line(self, run.output), r"\b(format|glinter|fact-checker)\b")

    def test_a_fast_check_whose_gap_run_counts_no_passed_test_fails_naming_the_gap_tests_part(self):
        run = shared_run("fast-gap-ran-nothing", "fast", PLANT_PASSED_GAPS="0")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bgap-tests\b")
        self.assertNotRegex(failed_line(self, run.output), r"\b(format|glinter|fact-checker)\b")
        self.assertIn("no test tagged gaps ran", run.output)

    def test_a_planted_code_rule_breach_fails_the_fast_check_naming_the_code_rule_tests_part(self):
        run = shared_run("fast-breach", "fast", prepare=lambda case: (case.repository / "test" / "code_rule" / "planted_test.gleam").write_text('// PLANTED_BREACH, which names the tags "gaps" and "code_rule"\n'))
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bcode-rule-tests\b")
        self.assertNotRegex(failed_line(self, run.output), r"\b(format|glinter|fact-checker|gap-tests)\b")

    def test_a_fast_check_whose_code_rule_run_counts_no_passed_test_fails_naming_the_code_rule_tests_part(self):
        run = shared_run("fast-code-rule-ran-nothing", "fast", PLANT_PASSED_CODE_RULE="0")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bcode-rule-tests\b")
        self.assertNotRegex(failed_line(self, run.output), r"\b(format|glinter|fact-checker|gap-tests)\b")
        self.assertIn("no test tagged code_rule ran", run.output)

    def test_the_fast_check_runs_each_tag_by_the_runners_own_filter_and_makes_no_folder_of_links(self):
        run = shared_run("fast", "fast")
        self.assertEqual(run.done.returncode, 0, run.output)
        tests = sorted(c for c in run.commands if c.startswith("built test"))
        self.assertEqual(
            tests, FAST_TAG_RUNS)
        self.assertEqual({line.rpartition(" shard=")[2] for line in run.shard.splitlines()}, {""}, "no run is given a shard")
        self.assertFalse([c for c in run.commands if "chosen_tests" in c], run.commands)

    def test_the_fast_check_runs_the_parts_it_names_and_no_other(self):
        run = shared_run("fast", "fast")
        self.assertEqual(run.done.returncode, 0, run.output)
        listed = re.findall(r"^\s*([a-z-]+)\s+(?:ok|FAILED)\b", run.output, re.MULTILINE)
        self.assertEqual(
            sorted(listed),
            ["code-rule-tests", "fact-checker", "format", "gap-tests", "gleam-build", "glinter", "quick-python", "registry-tests"])
        commands = run.commands
        self.assertTrue(any(c.startswith("gleam format --check") for c in commands), commands)
        self.assertIn("gleam build --warnings-as-errors", commands)
        self.assertLess(
            commands.index("gleam build --warnings-as-errors"), commands.index("built run -m glinter"),
            "glinter runs on the built code, after gleam-build")
        self.assertFalse(foreign_commands(commands), commands)
        self.assertIn(FACT_CHECKER_COMMAND, commands)
        for module in NOT_TEST_RUNS:
            if module != "glinter":
                self.assertFalse([c for c in commands if module in c], commands)

    def test_the_fast_check_gives_each_tagged_run_the_test_worker_count(self):
        run = shared_run("fast", "fast")
        tests = [c for c in run.commands if c.startswith("built test")]
        self.assertEqual(
            sorted(tests),
            FAST_TAG_RUNS,
            "the tagged runs run their modules at once, as the full check's test run does; the other tests run in the full check")
        for command in tests:
            self.assertLess(
                run.commands.index("gleam build --warnings-as-errors"), run.commands.index(command),
                "the tests run on the built code, after gleam-build")

    def test_a_failing_build_fails_the_fast_check_naming_it(self):
        def plant(case):
            executable(case.root / "tools" / "gleam", GLEAM_STUB.replace("build) exit 0", "build) exit 1"))

        run = shared_run("fast-build-fails", "fast", prepare=plant)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"gleam-build")
        self.assertRegex(
            run.output, r"(?m)^  glinter +skipped \(a part it needs failed: gleam-build\)")
        self.assertFalse([c for c in run.commands if c.startswith("built ")], run.commands)


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class WarnOnlyPartsTest(PlantedCheckCase):
    """The parts that only warn on a breach (a format error, glinter's style group, the fact
    checker's form checks): the breach prints a `check WARNING: rule NAME` line, one line of
    the rule fire log (`UTC-time NAME warn COMMIT`) is appended, and the part passes. A breach
    that does not warn (a glinter warning outside the style group, an error of glinter, a fact
    file error) fails the part and logs a failure. A passing run logs nothing."""

    def fires(self) -> list[list[str]]:
        log = self.root / "rule_fires.log"
        return [line.split(" ") for line in log.read_text().splitlines()] if log.exists() else []

    def plant_fact_file(self, text: str) -> None:
        path = self.repository / FACT_FILE
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def test_a_format_error_warns_logs_one_fire_and_the_part_passes(self):
        (self.repository / "src" / "planted.gleam").write_text("// PLANTED_FORMAT_ERROR\n")
        done = self.run_check("fast")
        self.assertEqual(done.returncode, 0, self.output(done))
        self.assertRegex(done.stdout, r"(?m)^check WARNING: rule format\b")
        self.assertRegex(done.stdout, r"(?m)^  format +ok\b")
        self.assertEqual([(fire[1], fire[2]) for fire in self.fires()], [("format", "warn")])
        self.assertEqual(self.fires()[0][3], self.git("rev-parse", "HEAD"))

    def test_a_failed_build_logs_one_failure(self):
        executable(self.root / "tools" / "gleam", GLEAM_STUB.replace("build) exit 0", "build) exit 1"))
        done = self.run_check("fast")
        self.assertNotEqual(done.returncode, 0, self.output(done))
        self.assertEqual([(fire[1], fire[2]) for fire in self.fires()], [("gleam_build", "fail")])

    def test_a_fire_log_that_cannot_be_written_is_reported_and_the_verdict_stands(self):
        (self.repository / "src" / "planted.gleam").write_text("// PLANTED_FORMAT_ERROR\n")
        blocked = self.root / "a_file"
        blocked.write_text("not a directory")
        path = blocked / "rule_fires.log"
        done = self.run_check("fast", GENESIS_RULE_FIRE_LOG=str(path))
        self.assertEqual(done.returncode, 0, self.output(done))
        self.assertIn("check WARNING: rule fire log not written: %s" % path, self.output(done))

    def test_a_run_with_no_breach_logs_nothing(self):
        done = self.run_check("fast")
        self.assertEqual(done.returncode, 0, self.output(done))
        self.assertEqual(self.fires(), [])

    def test_a_style_finding_of_glinter_warns_logs_one_fire_and_the_part_passes(self):
        rows = [
            "src/a.gleam:2: [warning] short_variable_name: Variable name 'x' is too short",
            "src/a.gleam:9: [warning] deep_nesting: nested too deep",
        ]
        done = self.run_check("fast", PLANT_GLINTER_OUTPUT="\n".join(rows))
        self.assertEqual(done.returncode, 0, self.output(done))
        self.assertRegex(done.stdout, r"(?m)^check WARNING: rule glinter_style\b")
        # Each finding is named in the summary, with its file, line and lint, since the part's own
        # output stays in its log and a count alone could not be acted on (#1586).
        for row in rows:
            self.assertIn("check WARNING: rule glinter_style: %s" % row, done.stdout)
        self.assertEqual([(fire[1], fire[2]) for fire in self.fires()], [("glinter_style", "warn")])

    def test_a_glinter_warning_outside_the_style_group_fails_the_part_and_logs_a_failure(self):
        rows = [
            "src/a.gleam:2: [warning] short_variable_name: Variable name 'x' is too short",
            "src/a.gleam:5: [warning] discarded_result: Result of this expression is being discarded",
        ]
        done = self.run_check("fast", PLANT_GLINTER_OUTPUT="\n".join(rows))
        self.assertNotEqual(done.returncode, 0, self.output(done))
        self.assertRegex(self.failed_line(done.stdout), r"\bglinter\b")
        self.assertEqual(sorted((fire[1], fire[2]) for fire in self.fires()), [("glinter", "fail"), ("glinter_style", "warn")])

    def test_an_error_of_glinter_fails_the_part_and_logs_a_failure(self):
        done = self.run_check("fast", PLANT_GLINTER_OUTPUT="src/a.gleam:1: [error] avoid_todo: todo", PLANT_GLINTER_FAILS="1")
        self.assertNotEqual(done.returncode, 0, self.output(done))
        self.assertRegex(self.failed_line(done.stdout), r"\bglinter\b")
        self.assertEqual([(fire[1], fire[2]) for fire in self.fires()], [("glinter", "fail")])

    def test_a_form_problem_of_the_fact_file_warns_logs_one_fire_and_the_part_passes_in_a_part_run(self):
        self.plant_fact_file("# PLANTED_FACT_FORM\n")
        done = self.run_check("part", "fact-checker")
        self.assertEqual(done.returncode, 0, self.output(done))
        self.assertRegex(done.stdout, r"(?m)^check WARNING: rule fact_checker_form\b")
        self.assertEqual([(fire[1], fire[2]) for fire in self.fires()], [("fact_checker_form", "warn")])

    def test_fast_fails_on_fact_file_form_problem(self):
        self.plant_fact_file("# PLANTED_FACT_FORM\n")
        done = self.run_check("fast")
        self.assertNotEqual(done.returncode, 0, self.output(done))
        self.assertRegex(self.failed_line(done.stdout), r"^check FAILED: fact-checker$")
        self.assertIn("rule fact_checker_form", done.stdout)
        self.assertEqual([(fire[1], fire[2]) for fire in self.fires()], [("fact_checker_form", "fail")])

    def test_a_fact_file_error_fails_the_part_and_logs_a_failure(self):
        self.plant_fact_file("# PLANTED_FACT_ERROR\n")
        done = self.run_check("fast")
        self.assertNotEqual(done.returncode, 0, self.output(done))
        self.assertRegex(self.failed_line(done.stdout), r"\bfact-checker\b")
        self.assertEqual([(fire[1], fire[2]) for fire in self.fires()], [("fact_checker", "fail")])


FACT_FILE = ".claude/skills/decoding-the-client/references/client-facts.toml"
# The runs of the tests of one tag that ./check fast makes, sorted.
FAST_TAG_RUNS = [
    "built test -- --tag code_rule --workers 2 --no-color",
    "built test -- --tag gaps --workers 2 --no-color",
    "built test -- --tag registry --workers 2 --no-color",
]
FACT_CHECKER_COMMAND = "python3.13 -I .claude/skills/decoding-the-client/scripts/check_facts.py"


def plant_fact_file_error(case: PlantedCheckCase) -> None:
    fact_file = case.repository / FACT_FILE
    fact_file.parent.mkdir(parents=True, exist_ok=True)
    fact_file.write_text("# PLANTED_FACT_ERROR\n")


def foreign_commands(commands: list[str]) -> list[str]:
    """The psql and python3.13 commands that are not the fact checker's call (its own script,
    and on a machine with the client the `-c` lookup of the client's path before it) or a run of
    one module of the quick set."""
    return [
        c for c in commands
        if c.startswith(("psql", "python3.13"))
        and c not in (FACT_CHECKER_COMMAND, "python3.13 -I -c ")
        and not c.startswith("python3.13 -I -m unittest discover -s scripts/")
    ]


def commit_new_file(case: PlantedCheckCase, path: str) -> None:
    """A commit on the branch that adds the file at path (from the repository's folder),
    or changes it when the planted repository has it."""
    case.settle()
    target = case.repository / path
    if target.exists():
        case.commit_change(path)
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text("# added on the branch\n")
    case.git("add", path)
    case.git("commit", "-q", "-m", "add %s" % path)


def parts_reported(output: str) -> list[str]:
    """The parts the summary lists, in order, whether they ran or were skipped."""
    return re.findall(r"^\s+([a-z-]+)\s+(?:ok|FAILED|skipped)\b", output, re.MULTILINE)


def scope_line(output: str) -> str:
    """The one line that says which scope the run took."""
    lines = [line for line in output.splitlines() if line.startswith("scope: ")]
    return lines[0] if len(lines) == 1 else "\n".join(lines)


# The full check's parts, in the order ./check prints them after branch-current.
EVERY_PART = [
    "format", "gleam-build", "glinter", "generated-tables", "gleam-test", "real-process", "bot-measure-exile", "bot-measure-dominion", "spell-sweep", "vendor-sweep", "item-sweep", "quest-walk", "real-tables", "world-data", "literal-area",
    "migrations", "squirrel", "client-suite", "fact-checker",
]
QUICK_PARTS = ["format", "fact-checker", "gleam-build", "glinter"]

# Files that guidance and untested tools are made of (the issue's light set), one per entry.
LIGHT_FILES = [
    "CLAUDE.md",
    ".claude/skills/writing-tests/SKILL.md",
    ".claude/skills/designing-processes/structure.md",
    ".claude/agents/implementer.md",
    "LICENSE",
    ".gitignore",
    "scripts/workflow/card.sh",
    "scripts/workflow/step_measure.py",
]


def plant_light_changes(case: PlantedCheckCase, paths=LIGHT_FILES) -> None:
    for path in paths:
        commit_new_file(case, path)


# A `git` that fails the one command PLANT_GIT_FAILS names (diff, ls-files) and runs the real one otherwise.
GIT_STUB = """#!/bin/sh
for argument in "$@"; do
  if [ -n "$PLANT_GIT_FAILS" ] && [ "$argument" = "$PLANT_GIT_FAILS" ]; then
    echo "planted git failure" >&2
    exit 128
  fi
done
exec "%s" "$@"
"""


def plant_failing_git(case: PlantedCheckCase) -> None:
    executable(case.root / "tools" / "git", GIT_STUB % shutil.which("git"))


def scoped_run(key: str, prepare, *arguments: str, **settings: str) -> Run:
    """A planted full check on a machine with the client, where the scope is chosen
    (CI's machine, with GENESIS_NO_CLIENT=1, always runs every part)."""
    return shared_run(key, *arguments, client=True, prepare=prepare, **settings)


def without_branch_current(output: str) -> list[str]:
    return [part for part in parts_reported(output) if part != "branch-current"]


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class LightScopeTest(unittest.TestCase):
    """When every file the branch changes since its merge base with main is guidance
    or a tool no part tests, the full check runs the fast parts and says so; any other
    changed file, or none at all, runs every part. CI's machine always runs every part."""

    def light(self) -> Run:
        return scoped_run("light-only", plant_light_changes)

    def assert_every_part(self, run: Run, named: str = "") -> None:
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertEqual(without_branch_current(run.output), EVERY_PART, run.output)
        line = scope_line(run.output)
        self.assertRegex(line, r"^scope: every part\b", run.output)
        self.assertIn(named, line, "the scope line says why")

    def assert_light(self, run: Run) -> None:
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertEqual(without_branch_current(run.output), QUICK_PARTS, run.output)
        self.assertRegex(scope_line(run.output), r"^scope: light\b", run.output)

    def test_a_branch_changing_only_light_files_runs_the_fast_parts_and_no_other(self):
        run = self.light()
        self.assert_light(run)
        self.assertFalse(foreign_commands(run.commands), run.commands)
        self.assertEqual([c for c in run.commands if c.startswith("built test")], [], "no test run, the gap tests' and the code-rule tests' either")

    def test_a_branch_changing_only_light_files_says_the_scope_and_why(self):
        line = scope_line(self.light().output)
        self.assertIn("merge base", line, "it names what the files were compared with")
        self.assertTrue(any(path in line for path in LIGHT_FILES), "and a file that made it light:\n" + line)

    def test_the_last_line_names_a_light_scope(self):
        self.assertRegex(self.light().output, r"(?m)^check passed \(scope: light\), wall time \d+s, budget \d+s$")

    def test_the_last_line_of_a_run_of_every_part_does_not_name_a_scope(self):
        run = scoped_run("light-and-other", self.plant_light_and_other)
        self.assertRegex(run.output, r"(?m)^check passed, wall time \d+s, budget \d+s$")

    def test_the_setup_check_and_the_branch_current_part_still_run_on_a_light_branch(self):
        run = self.light()
        self.assertIn("setup check passed", run.output)
        self.assertIn("branch-current", run.output)

    @staticmethod
    def plant_light_and_other(case: PlantedCheckCase) -> None:
        commit_new_file(case, "CLAUDE.md")
        commit_new_file(case, "src/planted.gleam")

    def test_one_light_file_and_one_other_file_run_every_part(self):
        self.assert_every_part(scoped_run("light-and-other", self.plant_light_and_other), "src/planted.gleam")

    def test_a_branch_changing_nothing_runs_every_part(self):
        self.assert_every_part(scoped_run("changing-nothing", lambda case: case.settle()), "no file")

    def test_a_file_under_the_skills_folder_that_is_not_markdown_is_not_light(self):
        for path in (
            ".claude/skills/decoding-the-client/references/client-facts.toml",
            ".claude/skills/decoding-the-client/references/facts/planted.toml",
            ".claude/skills/decoding-the-client/scripts/seed.py",
        ):
            with self.subTest(path=path):
                run = scoped_run("not-light " + path, lambda case, path=path: plant_light_changes(case, ["CLAUDE.md", path]))
                self.assert_every_part(run, path)

    def test_the_workflow_that_runs_the_parts_is_not_light_since_only_its_own_run_tests_it(self):
        run = scoped_run("not-light-workflow", lambda case: plant_light_changes(case, ["CLAUDE.md", ".github/workflows/check.yml"]))
        self.assert_every_part(run, ".github/workflows/check.yml")

    def test_the_check_script_and_its_tests_and_the_compiled_tools_under_dev_are_not_light(self):
        for path in ("check", "scripts/setup/test_check_script.py", "dev/planted.gleam", "dev/tools/planted.sh"):
            with self.subTest(path=path):
                run = scoped_run("not-light " + path, lambda case, path=path: plant_light_changes(case, ["CLAUDE.md", path]))
                self.assert_every_part(run, path)

    def test_a_branch_changing_only_the_migration_script_runs_every_part_since_the_migrations_part_runs_it(self):
        run = scoped_run("migration-script-only", lambda case: plant_light_changes(case, ["scripts/data/apply_migrations.sh"]))
        self.assert_every_part(run, "scripts/data/apply_migrations.sh")

    def test_an_edit_not_yet_committed_counts_as_a_change(self):
        def plant(case):
            plant_light_changes(case, ["CLAUDE.md"])
            (case.repository / "src" / "planted.gleam").write_text("// not committed\n")

        self.assert_every_part(scoped_run("light-and-untracked", plant), "src/planted.gleam")

    def test_a_file_deleted_on_the_branch_counts_as_a_change(self):
        def plant(case):
            commit_new_file(case, "CLAUDE.md")
            case.git("rm", "-q", "test/code_rule/planted_test.gleam")
            case.git("commit", "-q", "-m", "delete a file that is not light")

        self.assert_every_part(scoped_run("light-and-deleted", plant), "test/code_rule/planted_test.gleam")

    def test_a_branch_deleting_only_a_light_file_is_light(self):
        def plant(case):
            case.settle()
            case.git("rm", "-q", ".gitignore")
            case.git("commit", "-q", "-m", "delete a light file")

        self.assert_light(scoped_run("light-deleted", plant))

    def test_a_file_renamed_from_a_path_that_is_not_light_to_one_that_is_runs_every_part(self):
        # Git's rename detection would list only the new name, which is light.
        def plant(case):
            case.settle()
            case.git("mv", "test/code_rule/planted_test.gleam", "scripts/workflow/planted_test.sh")
            case.git("commit", "-q", "-m", "rename into the light set")

        self.assert_every_part(scoped_run("light-renamed", plant), "test/code_rule/planted_test.gleam")

    def test_a_light_path_with_a_space_in_it_is_light(self):
        run = scoped_run("light-with-space", lambda case: plant_light_changes(case, [".claude/skills/writing-tests/extra notes.md"]))
        self.assert_light(run)

    def test_a_path_with_a_space_in_it_that_is_not_light_is_named_whole(self):
        run = scoped_run("other-with-space", lambda case: plant_light_changes(case, ["CLAUDE.md", "src/my file.gleam"]))
        self.assert_every_part(run, "src/my file.gleam")

    def test_a_branch_changing_only_bot_free_files_still_runs_every_part_in_the_local_full_check(self):
        # The bot filter is for the pull request run only (`./check bot-scope`): a local full check has no nightly behind it.
        run = scoped_run("bot-free-only", lambda case: plant_light_changes(case, ["test/unit/planted_test.gleam"]))
        self.assert_every_part(run, "test/unit/planted_test.gleam")

    def test_without_a_merge_base_every_part_runs(self):
        def plant(case):
            plant_light_changes(case, ["CLAUDE.md"])
            case.git("branch", "-q", "-m", "main", "trunk")

        self.assert_every_part(scoped_run("light-no-main", plant), "merge base")

    def test_a_shallow_repository_runs_every_part_since_its_merge_base_cannot_be_established(self):
        def plant(case):
            plant_light_changes(case, ["CLAUDE.md"])
            make_the_repository_shallow(case)

        self.assert_every_part(scoped_run("light-shallow", plant), "shallow")

    def test_the_machine_of_ci_runs_every_part_on_a_light_branch(self):
        # GENESIS_NO_CLIENT=1 is what CI sets; GITHUB_ACTIONS is what its runner sets.
        for key, run in (
            ("light-no-client", shared_run("light-no-client", prepare=plant_light_changes)),
            ("light-github-actions", scoped_run("light-github-actions", plant_light_changes, GITHUB_ACTIONS="true")),
        ):
            with self.subTest(key=key):
                self.assert_every_part(run, "CI")

    def test_the_merge_base_is_with_origin_main_when_there_is_one(self):
        # origin/main is at the first commit, while the local main has moved on with a
        # change that is not light, and the branch adds a light file after it: against
        # origin/main the branch changes src, against main it would change CLAUDE.md alone.
        def plant(case):
            case.settle()
            case.git("checkout", "-q", "main")
            commit_new_file(case, "src/planted.gleam")
            set_origin_main(case, "main~1")
            case.git("checkout", "-q", "feature")
            case.git("reset", "-q", "--hard", "main")
            commit_new_file(case, "CLAUDE.md")

        self.assert_every_part(scoped_run("light-origin-main", plant), "src/planted.gleam")

    def test_a_git_diff_that_fails_runs_every_part_and_says_so(self):
        # What git diff would have listed is src/planted.gleam; ls-files alone lists a light file.
        def plant(case):
            plant_failing_git(case)
            commit_new_file(case, "src/planted.gleam")
            (case.repository / "CLAUDE.md").write_text("# not committed\n")

        run = scoped_run("light-diff-fails", plant, PLANT_GIT_FAILS="diff")
        self.assert_every_part(run, "git diff")

    def test_a_git_ls_files_that_fails_runs_every_part_and_says_so(self):
        # What git ls-files would have listed is src/planted.gleam; diff alone lists a light file.
        def plant(case):
            plant_failing_git(case)
            commit_new_file(case, "CLAUDE.md")
            (case.repository / "src" / "planted.gleam").write_text("// not committed\n")

        run = scoped_run("light-ls-files-fails", plant, PLANT_GIT_FAILS="ls-files")
        self.assert_every_part(run, "git ls-files")


def scope_run(key: str, base: str, prepare, **settings: str) -> Run:
    """A planted `./check scope BASE`, on CI's machine (no client, GITHUB_ACTIONS set)."""
    return shared_run("scope-" + key, "scope", base, prepare=prepare, GITHUB_ACTIONS="true", **settings)


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class ScopeModeTest(unittest.TestCase):
    """`./check scope BASE` is how CI's pull request run tells a light change from any other: it
    reads the files changed since BASE against the light set, prints the one `scope:` line the
    full check prints, and ends with 0 for a light change and 1 for any other case. It runs
    on CI's machine, which the full check's own scope never reads as light, and starts nothing
    else: no setup check, no part."""

    def test_the_scope_mode_names_a_light_change_by_its_exit_status_and_every_other_case_by_the_reason(self):
        def plant_other(case):
            plant_light_changes(case, ["CLAUDE.md", "src/planted.gleam"])

        def plant_workflow(case):
            plant_light_changes(case, ["CLAUDE.md", ".github/workflows/check.yml"])

        # (key, base, prepare, exit status, the line the output holds, why)
        rows = [
            ("light", "main", plant_light_changes, 0, "scope: light", "every changed file is in the light set"),
            ("other", "main", plant_other, 1, "scope: every part, because the branch changes src/planted.gleam", "one file is not light"),
            ("workflow", "main", plant_workflow, 1, "scope: every part, because the branch changes .github/workflows/check.yml", "the workflow is tested by its own run"),
            ("database-settings", "main", lambda case: plant_light_changes(case, ["scripts/data/database_settings.sh"]), 1, "scope: every part, because the branch changes scripts/data/database_settings.sh", "the script the tests' and the bots' database is set up with"),
            ("nothing", "HEAD", plant_light_changes, 1, "scope: every part, because the branch changes no file", "no file changed since BASE"),
            ("bad-base", "no-such-revision", plant_light_changes, 1, "git diff failed", "a base git cannot find: the files are not known"),
        ]
        for key, base, prepare, status, line, why in rows:
            with self.subTest(why):
                run = scope_run(key, base, prepare)
                self.assertEqual(run.done.returncode, status, run.output)
                self.assertIn(line, run.output)
                self.assertEqual(scope_line(run.output).count("\n"), 0, "one scope line")
                self.assertEqual(run.commands, [], "no part and no setup check ran")
                self.assertNotIn("setup check passed", run.output)

    def test_the_scope_mode_without_a_base_is_refused_with_the_usage(self):
        run = shared_run("scope-no-base", "scope")
        self.assertEqual(run.done.returncode, 2, run.output)
        self.assertIn("usage", run.output.lower())
        self.assertEqual(run.commands, [])


def bot_scope_run(key: str, base: str, prepare, **settings: str) -> Run:
    """A planted `./check bot-scope BASE`, on CI's machine (no client, GITHUB_ACTIONS set)."""
    return shared_run("bot-scope-" + key, "bot-scope", base, prepare=prepare, GITHUB_ACTIONS="true", **settings)


def plant_bot_file_then(change):
    """A planted repository whose first commit holds src/planted.gleam, a file a bot reads, and `change(case)` on the branch."""
    def plant(case):
        (case.repository / "src" / "planted.gleam").write_text("// a bot reads this\n")
        case.settle()
        change(case)
    return plant


def rename_the_bot_file(case: PlantedCheckCase) -> None:
    (case.repository / "test" / "unit").mkdir(parents=True)
    case.git("mv", "src/planted.gleam", "test/unit/planted_test.gleam")
    case.git("commit", "-q", "-m", "rename a bot file to a free name")


def delete_the_bot_file(case: PlantedCheckCase) -> None:
    case.git("rm", "-q", "src/planted.gleam")
    case.git("commit", "-q", "-m", "delete a bot file")


def plant_test_module_naming(tag: str):
    """A branch that adds test/unit/planted_test.gleam, a module that names the tag."""
    def plant(case):
        case.settle()
        target = case.repository / "test" / "unit" / "planted_test.gleam"
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text('pub fn planted_test() {\n  unitest.tag("%s")\n}\n' % tag)
        case.git("add", "test/unit/planted_test.gleam")
        case.git("commit", "-q", "-m", "add a test module naming " + tag)
    return plant


def plant_changes_and_failing_ls_files(case: PlantedCheckCase) -> None:
    plant_failing_git(case)
    commit_new_file(case, "test/unit/planted_test.gleam")
    (case.repository / "src" / "planted.gleam").write_text("// not committed\n")


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class BotScopeModeTest(unittest.TestCase):
    """`./check bot-scope BASE` is how CI's pull request run tells a change no bot reads from any other: it
    reads the files changed since BASE against the light set and the bot-free set (the test modules no
    bot test imports), prints the one `scope:` line and ends with 0 when every file is one of them and 1 for
    any other case. It starts nothing else: no setup check, no part."""

    def test_the_bot_scope_mode_names_a_bot_free_change_by_its_exit_status_and_every_other_case_by_the_reason(self):
        def plant(*paths):
            return lambda case: plant_light_changes(case, list(paths))

        runs = "scope: bots run, because the branch changes "
        # (key, base, prepare, exit status, the line the output holds, why)
        rows = [
            ("free", "main", plant("test/unit/planted_test.gleam"), 0, "scope: bot-free", "a test module no bot test imports"),
            ("light", "main", plant_light_changes, 0, "scope: bot-free", "guidance and tools are bot-free too"),
            ("free-and-light", "main", plant("test/unit/planted_test.gleam", "CLAUDE.md"), 0, "scope: bot-free", "bot-free and light files together"),
            ("src", "main", plant("src/planted.gleam"), 1, runs + "src/planted.gleam", "a source file, which every bot imports"),
            ("mix", "main", plant("test/unit/planted_test.gleam", "src/planted.gleam"), 1, runs + "src/planted.gleam", "one free file and one source file"),
            ("check", "main", plant("check"), 1, runs + "check", "the check script runs the part"),
            ("workflow", "main", plant(".github/workflows/check.yml"), 1, runs + ".github/workflows/check.yml", "the workflow is tested by its own run"),
            ("tool-versions", "main", plant(".tool-versions"), 1, runs + ".tool-versions", "the toolchain the bots are built with"),
            ("gleam-toml", "main", plant("gleam.toml"), 1, runs + "gleam.toml", "the dependencies the bots are built with"),
            ("migration", "main", plant("priv/migrations/0001_planted.sql"), 1, runs + "priv/migrations/0001_planted.sql", "the bots' database is built from the migrations"),
            ("client-table", "main", plant("test/fixture/client_tables/Planted.tsv"), 1, runs + "test/fixture/client_tables/Planted.tsv", "a fixture the bots read, though it sits under test"),
            ("client-topic", "main", plant("test/fixture/client_topics/planted.tsv"), 1, runs + "test/fixture/client_topics/planted.tsv", "a topic's rows, which the bots read with the base's"),
            ("unknown", "main", plant("planted_folder/planted.txt"), 1, runs + "planted_folder/planted.txt", "a top-level path the list does not name runs the bots"),
            ("nothing", "HEAD", plant_light_changes, 1, runs + "no file", "no file changed since BASE"),
            ("bad-base", "no-such-revision", plant_light_changes, 1, "git diff failed", "a base git cannot find: the files are not known"),
            ("ls-files-fails", "main", plant_changes_and_failing_ls_files, 1, "git ls-files failed", "an untracked source file would be missed"),
            ("renamed", "main", plant_bot_file_then(rename_the_bot_file), 1, runs + "src/planted.gleam", "a bot file renamed to a free name: git's rename detection would list only the free name"),
            ("deleted", "main", plant_bot_file_then(delete_the_bot_file), 1, runs + "src/planted.gleam", "a deleted bot file"),
            ("space", "main", plant("test/unit/planted_test.gleam", "src/my file.gleam"), 1, runs + "src/my file.gleam", "a path with a space is named whole"),
            ("database-settings", "main", plant("scripts/data/database_settings.sh"), 1, runs + "scripts/data/database_settings.sh", "the script the bots' database is set up with"),
            ("exile-tag", "main", plant_test_module_naming("bot_measure_exile"), 1, runs + "test/unit/planted_test.gleam", "a test module the bot-measure exile part runs"),
            ("dominion-tag", "main", plant_test_module_naming("bot_measure_dominion"), 1, runs + "test/unit/planted_test.gleam", "a test module the bot-measure dominion part runs"),
        ]
        for key, base, prepare, status, line, why in rows:
            with self.subTest(why):
                settings = {"PLANT_GIT_FAILS": "ls-files"} if key == "ls-files-fails" else {}
                run = bot_scope_run(key, base, prepare, **settings)
                self.assertEqual(run.done.returncode, status, run.output)
                self.assertIn(line, run.output)
                self.assertEqual(scope_line(run.output).count("\n"), 0, "one scope line")
                self.assertEqual(run.commands, [], "no part and no setup check ran")
                self.assertNotIn("setup check passed", run.output)

    def test_the_bot_scope_mode_without_a_base_is_refused_with_the_usage_and_starts_no_part(self):
        run = shared_run("bot-scope-no-base", "bot-scope")
        self.assertEqual(run.done.returncode, 2, run.output)
        self.assertIn("usage", run.output.lower())
        self.assertIn("bot-scope", run.output, "the usage names the mode")
        self.assertEqual(run.commands, [])


# The test a bot-measure part runs, and the paths its bots read while they run: the folders of the fixtures
# (test/fixture/bot_measure, client_tables, client_topics and world_data_bot_measure), the migrations, and the scripts that
# build the bots' database.
BOT_TEST = "test/root/game_wire_quest_test.gleam"
BOT_RUNTIME_PATHS = [
    "test/fixture/bot_measure", "test/fixture/client_tables", "test/fixture/client_topics", "test/fixture/world_data_bot_measure", "priv/migrations",
    "scripts/data/apply_migrations.sh", "scripts/data/database_settings.sh", "scripts/setup/sha256.sh",
]


def module_file(module: str) -> Path | None:
    for folder in ("src", "dev", "test"):
        found = REPOSITORY / folder / (module + ".gleam")
        if found.exists():
            return found
    return None


def files_under(path: str) -> list[str]:
    """The path itself when it is a file, else every file under it."""
    found = REPOSITORY / path
    if found.is_dir():
        return sorted(str(each.relative_to(REPOSITORY)) for each in found.rglob("*") if each.is_file())
    return [path] if found.is_file() else []


def bot_reach() -> list[str]:
    """Every file of the repository the bot-measure test reaches: the modules it imports, directly or not
    (src, dev and test), the folders and scripts it reads by path (the list above, and every path of the
    scripts, priv or test/fixture folders that a module of the closure names in a string)."""
    seen: set[Path] = set()
    todo = [REPOSITORY / BOT_TEST]
    while todo:
        module = todo.pop()
        if module in seen:
            continue
        seen.add(module)
        todo.extend(found for name in re.findall(r"(?m)^import ([a-z0-9_/]+)", module.read_text()) if (found := module_file(name)))
    reach = {str(module.relative_to(REPOSITORY)) for module in seen}
    paths = list(BOT_RUNTIME_PATHS)
    for module in seen:
        paths.extend(re.findall(r'"((?:scripts|priv|test/fixture)/[A-Za-z0-9_./-]*)"', module.read_text()))
    for path in paths:
        reach.update(files_under(path.rstrip("/")))
    return sorted(reach)


def paths_the_check_holds(matcher: str, paths: list[str]) -> list[str]:
    """The paths that the check script's own MATCHER (a function of the text from `light_set=(` to the
    comment of history_is_shallow, run in one shell) accepts."""
    text = CHECK.read_text()
    matchers = text[text.index("light_set=("):text.index("# history_is_shallow")]
    script = matchers + '\nwhile IFS= read -r path; do if %s "$path"; then echo "$path"; fi; done\n' % matcher
    done = subprocess.run(["bash", "-c", script], input="\n".join(paths) + "\n", capture_output=True, text=True)
    assert done.returncode == 0 and done.stderr == "", done.stderr
    return done.stdout.split("\n")[:-1]


def bot_free_among(paths: list[str]) -> list[str]:
    """The paths the bot-free set holds, light set included."""
    return paths_the_check_holds("in_bot_free_set", paths)


def light_among(paths: list[str]) -> list[str]:
    """The paths the light set holds: CI skips every leg that is not fast for them, the bot legs too."""
    return paths_the_check_holds("in_light_set", paths)


class BotReachTest(unittest.TestCase):
    def test_no_file_the_bot_measure_test_reaches_by_import_or_by_a_path_it_reads_is_bot_free(self):
        reach = bot_reach()
        for path in (BOT_TEST, "src/genesis_prime/data/table/quest2.gleam", "test/support/database_support.gleam", "test/tools/owned_test.gleam", "priv/migrations/0000_schema_migration.sql", *BOT_RUNTIME_PATHS[5:]):
            self.assertIn(path, reach, "the closure holds the files it is known to")
        self.assertEqual(bot_free_among(reach), [], "a file a bot reads changes what the bots do, so the pull request runs them")
        self.assertEqual(light_among(reach), [], "CI skips the bot legs for a light change whatever the bot-free set says, so no file a bot reads is light")


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class SeedTest(unittest.TestCase):
    """The seeds of the test runs are printed whether the check passes or fails, so
    a failure can be run again with the same order (`gleam test -- --seed N`)."""

    def test_the_seeds_of_both_test_runs_are_printed_when_the_check_passes(self):
        run = shared_run("full")
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.done.stdout, r"(?m)^  gleam-test seeds: 111 222$")


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class SerialTestsTest(unittest.TestCase):
    """Tests that share a machine-wide resource (a child node's epmd and ports)
    are tagged `serial`: the test run skips them while it runs the others
    together (GENESIS_TEST_SKIP_SERIAL=1), and a second run, with no workers,
    runs only them one at a time (the tests started with `--tag serial`)."""

    def test_the_full_check_runs_the_serial_tests_in_a_second_run_one_at_a_time(self):
        suites = [c for c in shared_run("full").commands if c.startswith("built test")]
        self.assertEqual(sorted(suites), sorted([FIRST_RUN, SERIAL_RUN, REAL_PROCESS_RUN, *BOT_MEASURE_RUNS]))
        self.assertLess(suites.index(FIRST_RUN), suites.index(SERIAL_RUN), "the serial run follows the first")

    def test_the_run_of_the_other_tests_skips_the_serial_ones(self):
        runs = [line for line in shared_run("full").environment.splitlines() if line.startswith("built test") and not any(run in line for run in [REAL_PROCESS_RUN, *BOT_MEASURE_RUNS])]
        self.assertEqual(runs[0], "%s GENESIS_TEST_SKIP_SERIAL=1 GENESIS_TEST_SKIP_WORLD_DATA=1 GENESIS_TEST_SKIP_REAL_PROCESS=1 GENESIS_TEST_SKIP_BOT_MEASURE_EXILE=1 GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION=1 GENESIS_TEST_SKIP_CLIENT_ROWS=1 GENESIS_TEST_SKIP_REAL_TABLES=1 GENESIS_TEST_SKIP_SPELL_SWEEP=1 GENESIS_TEST_SKIP_VENDOR_SWEEP=1 GENESIS_TEST_SKIP_ITEM_SWEEP=1 GENESIS_TEST_SKIP_QUEST_WALK=1" % FIRST_RUN)
        self.assertEqual(runs[1], "%s GENESIS_TEST_SKIP_SERIAL= GENESIS_TEST_SKIP_WORLD_DATA= GENESIS_TEST_SKIP_REAL_PROCESS= GENESIS_TEST_SKIP_BOT_MEASURE_EXILE= GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION= GENESIS_TEST_SKIP_CLIENT_ROWS= GENESIS_TEST_SKIP_REAL_TABLES= GENESIS_TEST_SKIP_SPELL_SWEEP= GENESIS_TEST_SKIP_VENDOR_SWEEP= GENESIS_TEST_SKIP_ITEM_SWEEP= GENESIS_TEST_SKIP_QUEST_WALK=" % SERIAL_RUN)

    def test_a_failure_in_the_serial_run_fails_the_gleam_test_part(self):
        def plant(case):
            executable(case.root / "tools" / "gleam", GLEAM_STUB.replace(
                'if [ "$1" = test ] &&', 'case "$*" in "test -- --tag serial"*) exit 1 ;; esac\nif [ "$1" = test ] &&'))

        run = shared_run("serial-fails", prepare=plant)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bgleam-test\b")

    def test_the_fast_check_runs_no_serial_run(self):
        self.assertFalse([c for c in shared_run("fast", "fast").commands if "--tag serial" in c])


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class CodeRuleAndRegistryTestsTest(unittest.TestCase):
    """The tests tagged `code_rule` and `registry` are not a part of their own: the
    full check's gleam-test part runs them, in the run that skips no tag of theirs.
    The planted `gleam` fails a run that runs a tag's tests (no `--tag` at all, or
    that tag) when the planted breach of that tag is present."""

    def test_a_planted_code_rule_breach_fails_the_full_check_naming_the_gleam_test_part(self):
        run = shared_run("full-breach", prepare=lambda case: (case.repository / "test" / "code_rule" / "planted_test.gleam").write_text("// PLANTED_BREACH\n"))
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bgleam-test\b")

    def test_a_planted_failing_registry_test_fails_the_full_check_naming_the_gleam_test_part(self):
        def plant(case):
            (case.repository / "test").mkdir(exist_ok=True)
            (case.repository / "test" / "planted_registry_test.gleam").write_text("// PLANTED_REGISTRY_FAILURE\n")

        run = shared_run("full-registry-failure", prepare=plant)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bgleam-test\b")

    def test_the_full_check_lists_no_part_of_their_own_for_them(self):
        run = shared_run("full")
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertNotRegex(run.output, r"(?m)^  (code-rules|registry-tests)\b")


REGION = 2048 * 1024 * 1024


def literal_limit_percent() -> int:
    """The share of the literal region the check allows, as the check states it."""
    found = re.findall(r"(?m)^literal_limit_percent=(\d+)$", CHECK.read_text())
    assert len(found) == 1, found
    return int(found[0])


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class LiteralAreaTest(unittest.TestCase):
    """The persistent terms of a test run live in a literal region of 2 GiB, and a
    run that fills it dies partway (`literal_alloc: Cannot allocate`). The full
    check reads the highest carriers size the run recorded and warns over a share
    of the region, so the margin cannot vanish unnoticed again. The limit is on the
    harness's own memory, so the part is `ok` and the check passes whatever the
    peak, a missing peak file or +MIscs: only a `check WARNING` line differs.

    The planted `gleam test` writes PLANT_LITERAL_PEAK bytes into the file it is
    given, as the real test run does."""

    def at(self, peak: int, **settings: str) -> Run:
        return shared_run("literal-%s-%s" % (peak, sorted(settings.items())), PLANT_LITERAL_PEAK=str(peak), **settings)

    def limit(self) -> int:
        return REGION * literal_limit_percent() // 100

    def assert_part_ok(self, run: Run) -> None:
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.done.stdout, r"(?m)^  literal-area +ok\b")
        self.assertRegex(run.done.stdout, r"(?m)^check passed\b")

    def warnings(self, run: Run) -> list:
        """The summary's warning lines, the budget's apart."""
        return [line for line in run.done.stdout.splitlines()
                if line.startswith("check WARNING: ") and not WARNING.match(line)]

    def test_the_test_vm_reserves_the_literal_region_the_check_measures_against_test(self):
        flags = subprocess.run(
            ["sh", "-c", '. scripts/setup/environment.sh && printf %s "$ERL_AFLAGS"'],
            cwd=REPOSITORY, env={"PATH": os.environ["PATH"], "GENESIS_HOME": "/nonexistent", "GENESIS_NO_CLIENT": "1"},
            capture_output=True, text=True, check=True,
        ).stdout
        reserved = re.findall(r"\+MIscs (\d+)", flags)
        found = re.findall(r"(?m)^literal_region_bytes=(\d+)$", CHECK.read_text())
        self.assertEqual(len(found), 1, found)
        self.assertEqual(reserved, ["2048"], flags)
        self.assertEqual(int(reserved[0]) * 2**20, int(found[0]))
        self.assertEqual(int(found[0]), 2 * 1024**3)

    def test_the_literal_warning_stays_at_85_percent_of_the_reserved_region_test(self):
        self.assertEqual(literal_limit_percent(), 85)
        quiet = self.at(1006 * 2**20)
        self.assert_part_ok(quiet)
        self.assertEqual(self.warnings(quiet), [])
        self.assertIn("MiB of 2048 MiB", quiet.done.stdout)
        loud = self.at(1800 * 2**20)
        self.assert_part_ok(loud)
        (warning,) = self.warnings(loud)
        self.assertTrue(warning.startswith("check WARNING: literal area over 85% of its region: "), warning)

    def test_a_run_whose_peak_is_under_the_limit_passes_and_prints_its_share(self):
        peak = self.limit() // 2
        run = self.at(peak)
        self.assert_part_ok(run)
        self.assertEqual(self.warnings(run), [])
        tenths = peak * 1000 // REGION
        self.assertRegex(
            run.done.stdout,
            r"(?m)^  literal area: peak %d MiB of 2048 MiB \(%d\.%d%%\), limit %d%%$"
            % (peak // 2**20, tenths // 10, tenths % 10, literal_limit_percent()),
        )

    def test_a_run_whose_peak_is_exactly_the_limit_passes_without_a_warning(self):
        run = self.at(self.limit())
        self.assert_part_ok(run)
        self.assertEqual(self.warnings(run), [])

    def test_a_run_whose_peak_is_over_the_limit_passes_the_check_with_a_warning_and_still_prints_its_share(self):
        for peak in (self.limit() + 1, REGION * 99 // 100):
            with self.subTest(peak=peak):
                run = self.at(peak)
                self.assert_part_ok(run)
                self.assertRegex(run.done.stdout, r"(?m)^  literal area: peak %d MiB of 2048 MiB" % (peak // 2**20))
                (warning,) = self.warnings(run)
                self.assertTrue(warning.startswith("check WARNING: literal area over %d%% of its region: " % literal_limit_percent()), warning)

    def test_a_run_that_wrote_no_peak_passes_the_check_with_a_warning(self):
        run = shared_run("literal-no-file", PLANT_LITERAL_PEAK="none")
        self.assert_part_ok(run)
        (warning,) = self.warnings(run)
        self.assertTrue(warning.startswith("check WARNING: no literal area peak recorded: the test run wrote none"), warning)

    def test_a_larger_region_set_through_any_erlang_flags_variable_passes_the_check_with_a_warning(self):
        for variable in ("ERL_FLAGS", "ERL_AFLAGS", "ERL_ZFLAGS", "ELIXIR_ERL_OPTIONS"):
            with self.subTest(variable=variable):
                run = shared_run("literal-miscs-" + variable, **{variable: "+MIscs 4096"})
                self.assert_part_ok(run)
                (warning,) = self.warnings(run)
                self.assertTrue(warning.startswith("check WARNING: +MIscs set in "), warning)

    def test_only_the_first_test_run_is_given_the_file(self):
        run = self.at(1)
        peak_log = [line for line in run.peak.splitlines() if line.startswith("built test")]
        self.assertEqual(
            sorted(peak_log),
            sorted(["%s peak_file=given" % FIRST_RUN, *["%s peak_file=" % run for run in (SERIAL_RUN, REAL_PROCESS_RUN, *BOT_MEASURE_RUNS)]]),
        )

    def part_at(self, part: str, test_run_peak: int, part_peak) -> Run:
        """A run in which the part's run (and only it) peaks at part_peak, the others at the first run's."""
        variable = "PLANT_%s_LITERAL_PEAK" % part.replace("-", "_").upper()
        return shared_run(
            "literal-%s-%s-%s" % (part, test_run_peak, part_peak), client=True,
            PLANT_LITERAL_PEAK=str(test_run_peak), **{variable: str(part_peak)}, **WORLD_DATA)

    def test_the_runs_that_hold_the_whole_client_tables_or_the_world_database_record_a_peak(self):
        # Each such VM holds the persistent terms of the tables and what the tests derive from
        # them, in a literal region the first run's peak does not include.
        self.assertTrue({"real-tables", "world-data"} <= set(parts_with_a_peak()), parts_with_a_peak())

    def test_a_tagged_runs_peak_is_measured_in_its_own_region_and_printed_beside_the_first_runs(self):
        for part in parts_with_a_peak():
            with self.subTest(part=part):
                first, own = self.limit() // 2, self.limit() // 3
                run = self.part_at(part, first, own)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertIn("literal area: peak %d MiB of 2048 MiB" % (first // 2**20), run.done.stdout)
                self.assertIn("literal area of the %s run: peak %d MiB of 2048 MiB" % (part, own // 2**20), run.done.stdout)

    def test_a_tagged_run_over_the_limit_warns_naming_the_run_though_the_first_run_is_under_it(self):
        for part in parts_with_a_peak():
            with self.subTest(part=part):
                run = self.part_at(part, self.limit() // 2, self.limit() + 1)
                self.assert_part_ok(run)
                (warning,) = self.warnings(run)
                self.assertTrue(warning.startswith("check WARNING: literal area of the %s run over %d%% of its region" % (part, literal_limit_percent())), warning)

    def test_a_first_run_over_the_limit_warns_though_the_tagged_runs_are_under_it(self):
        under = {"PLANT_%s_LITERAL_PEAK" % tag.upper(): str(self.limit() // 2) for part, tag in tagged_parts() if part in parts_with_a_peak()}
        run = shared_run("literal-first-over", client=True, PLANT_LITERAL_PEAK=str(self.limit() + 1), **under, **WORLD_DATA)
        self.assert_part_ok(run)
        (warning,) = self.warnings(run)
        self.assertTrue(warning.startswith("check WARNING: literal area over %d%% of its region" % literal_limit_percent()), warning)

    def test_a_tagged_run_that_wrote_no_peak_warns_naming_the_run(self):
        for part in parts_with_a_peak():
            with self.subTest(part=part):
                run = self.part_at(part, self.limit() // 2, "none")
                self.assert_part_ok(run)
                (warning,) = self.warnings(run)
                self.assertTrue(warning.startswith("check WARNING: no literal area peak recorded: the %s run wrote none" % part), warning)

    def test_the_first_run_and_the_runs_of_the_parts_with_a_peak_are_given_the_file_and_no_other_run_is(self):
        run = shared_run("world-data-on", client=True, **WORLD_DATA)
        peak_log = sorted(line for line in run.peak.splitlines() if line.startswith("built test"))
        self.assertEqual(peak_log, sorted(
            ["%s peak_file=given" % FIRST_RUN, "%s peak_file=" % SERIAL_RUN, *["%s peak_file=" % run for run in (REAL_PROCESS_RUN, *BOT_MEASURE_RUNS)],
             tag_run("client_rows") + " peak_file="]
            + ["%s peak_file=%s" % (tag_run(tag), "given" if part in parts_with_a_peak() else "")
               for part, tag in tagged_parts()]))

    def test_the_part_is_skipped_when_the_build_it_needs_failed(self):
        def plant(case):
            executable(case.root / "tools" / "gleam", GLEAM_STUB.replace("build) exit 0", "build) exit 1"))

        run = shared_run("literal-build-fails", prepare=plant)
        self.assertRegex(run.done.stdout, r"(?m)^  literal-area +skipped \(a part it needs failed: gleam-build\)")

    def test_the_fast_check_does_not_measure_the_area(self):
        self.assertNotIn("literal-area", shared_run("fast", "fast").output)


# The worker count the check gives `gleam test` when GENESIS_TEST_WORKERS is not set: 2, from runs
# of the full check with 1 and with 2 (its wall time and literal area peak). A change of it is a
# change here with the measurement that justifies it.
TEST_WORKERS = "2"

# The two runs of the gleam-test part, as the check starts them: each is ended at unitest's limit of
# 60 s a test (--timeout, in milliseconds) and writes unitest's JSON report of each test's duration
# (--json-report, the stub shows the file's path as REPORT), which the summary adds up per module.
FIRST_RUN = "built test -- --workers %s --timeout 60000 --json-report REPORT --no-color" % TEST_WORKERS
SERIAL_RUN = "built test -- --tag serial --timeout 60000 --json-report REPORT --no-color"
def test_run_report_paths(run):
    """The report files of the gleam-test part's two runs (a part with a limit of its own is given one too)."""
    return [path for path in run.report_paths.splitlines() if Path(path).name.startswith("gleam-test.")]


# The tags of the parts with a limit of its own (a row of part_limits in check): each such part's
# run is given a report file, which the stub shows as REPORT.
LIMITED_TAGS = ["bot_measure_exile", "bot_measure_dominion", "client_rows", "vendor_sweep", "quest_walk", "world_data"]


# The real-process part's one run: its tag, two tests at once, with a report though it has no limit.
REAL_PROCESS_RUN = "built test -- --tag real_process --workers 2 --json-report REPORT --no-color --timeout 60000"


def tag_run(tag):
    """The command of the part that runs the tag alone, with its report when its part has one."""
    return "built test -- --tag " + tag + (" --json-report REPORT" if tag in LIMITED_TAGS else "")


# Each bot-measure part's one run: its tag, alone.
BOT_MEASURE_EXILE_RUN = "built test -- --tag bot_measure_exile --no-color --json-report REPORT"
BOT_MEASURE_DOMINION_RUN = "built test -- --tag bot_measure_dominion --no-color --json-report REPORT"
BOT_MEASURE_RUNS = [BOT_MEASURE_EXILE_RUN, BOT_MEASURE_DOMINION_RUN]


WORLD_DATA = {"GENESIS_WORLD_DATA": "/planted/world-data"}


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class ParallelPartsTest(unittest.TestCase):
    """After gleam-build, the parts that read the build run beside the test run: glinter,
    generated-tables, squirrel, the world-data run and the boot-test run start while `gleam test` is still
    running. The planted
    `gleam test` (PLANT_RENDEZVOUS) waits for each of them to have started and fails
    when one has not, so what is tested is the order of the parts, not their times. The
    planted gleam ends the wait on an event, never on a clock, but gives up after 300
    polls of 0.1 s (PLANT_RENDEZVOUS_POLLS) so a part run after the tests fails the run
    instead of hanging it; the control test, which must reach that, sets 100 polls, a
    sixth of its 60 s run timeout."""

    def test_the_full_check_starts_glinter_generated_tables_squirrel_the_world_data_run_and_the_boot_test_run_while_the_test_run_is_running(self):
        run = shared_run("rendezvous-full", client=True, PLANT_RENDEZVOUS="1", **WORLD_DATA)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.output, r"(?m)^  gleam-test +ok\b")
        self.assertNotIn("had not started", run.output)

    def test_a_test_run_that_has_a_part_it_should_run_beside_unstarted_fails_the_planted_check(self):
        # The planted tool's own control: with the world-data run never started (no
        # GENESIS_WORLD_DATA here), the rendezvous cannot be met, and the test run fails
        # naming it, so a pass above means every part had started.
        run = shared_run("rendezvous-unmet", client=True, timeout=60, PLANT_RENDEZVOUS="1", PLANT_RENDEZVOUS_POLLS="100")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bgleam-test\b")
        self.assertIn("world_data had not started", run.output)

    def test_the_part_list_has_no_message_codec_part_and_runs_no_generate_messages(self):
        run = shared_run("full")
        self.assertNotIn("message-codec", run.output)
        self.assertFalse([c for c in run.commands if "generate_messages" in c], run.commands)

    def test_the_full_check_lists_every_part_once_in_order(self):
        run = shared_run("full")
        self.assertEqual(
            [part for part in parts_reported(run.output) if part != "branch-current"], EVERY_PART)

    def test_the_parts_that_read_the_build_are_skipped_when_the_build_fails(self):
        def plant(case):
            executable(case.root / "tools" / "gleam", GLEAM_STUB.replace("build) exit 0", "build) exit 1"))

        run = shared_run("build-fails-all", prepare=plant)
        self.assertNotIn("built run -m squirrel check", run.commands)
        for part in ("glinter", "generated-tables", "gleam-test", "real-process", "bot-measure-exile", "bot-measure-dominion", "spell-sweep", "vendor-sweep", "item-sweep", "quest-walk", "real-tables", "world-data", "literal-area", "squirrel"):
            with self.subTest(part=part):
                self.assertRegex(run.output, r"(?m)^  %s +skipped \(a part it needs failed: gleam-build\)" % part)


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class BuiltCodeTest(unittest.TestCase):
    """After gleam-build no part compiles again. gleam rewrites every package's .app file
    on each `gleam build`, `gleam run` and `gleam test`, even with nothing changed (gleam
    1.19.2), and a test VM that is loading its applications while another gleam rewrites
    them reads an empty file and dies at start (the first gleam-test run of CI run
    42349388041). So each part that follows gleam-build starts the built code itself
    (run_built), the way gleam does: erl with `-pa` for each package's ebin, `-eval
    genesis_prime@@main:run(MODULE)`, `-noshell` and the program's arguments after
    `-extra`, which is where the argv package reads them (seen with a spy erl on PATH
    under `gleam run` and `gleam test`)."""

    COMPILING = re.compile(r"gleam (build|run|test)\b")

    def compiles_after_the_build(self, commands: list[str]) -> list[str]:
        build = commands.index("gleam build --warnings-as-errors")
        return [c for c in commands[build + 1:] if self.COMPILING.match(c)]

    def test_after_gleam_build_the_full_check_starts_every_part_on_the_built_code_and_compiles_nothing(self):
        run = shared_run("world-data-on", client=True, **WORLD_DATA)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertEqual(self.compiles_after_the_build(run.commands), [])
        self.assertEqual(
            sorted(c for c in run.commands if c.startswith("built ")),
            sorted([
                "built run -m glinter",
                "built run -m tools/table_generator check",
                "built run -m squirrel check",
                FIRST_RUN,
                SERIAL_RUN,
                *BOT_MEASURE_RUNS,
                tag_run("client_rows"),
                REAL_PROCESS_RUN,
                tag_run("real_tables"),
                "built test -- --tag spell_sweep",
                tag_run("vendor_sweep"),
                "built test -- --tag item_sweep",
                tag_run("quest_walk"),
                tag_run("world_data"),
            ]))

    def test_after_gleam_build_the_fast_check_starts_every_part_on_the_built_code_and_compiles_nothing(self):
        run = shared_run("fast", "fast")
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertEqual(self.compiles_after_the_build(run.commands), [])
        self.assertEqual(
            sorted(c for c in run.commands if c.startswith("built ")),
            sorted(["built run -m glinter", *FAST_TAG_RUNS]))

    def test_a_part_is_started_with_the_packages_built_and_its_arguments_after_extra(self):
        lines = [line for line in shared_run("full").erl.splitlines() if "--tag serial --timeout 60000" in line]
        self.assertEqual(len(lines), 1, lines)
        self.assertRegex(
            lines[0],
            r"^erl -pa /\S+/build/dev/erlang/alpha/ebin -pa /\S+/build/dev/erlang/beta/ebin"
            r" -eval genesis_prime@@main:run\(genesis_prime_test\) -noshell -extra --tag serial --timeout 60000 --json-report /\S+\.json --no-color$")

    def test_a_part_that_takes_no_arguments_is_started_with_none_after_extra(self):
        lines = [line for line in shared_run("full").erl.splitlines() if "run(glinter)" in line]
        self.assertEqual(len(lines), 1, lines)
        self.assertTrue(lines[0].endswith("-noshell -extra"), lines[0])

    def test_a_started_part_that_fails_fails_that_part_and_no_other(self):
        def plant(case):
            executable(case.root / "tools" / "gleam", GLEAM_STUB.replace(
                'case "$1" in\n  format)', 'if [ "$*" = "run -m glinter" ]; then exit 3; fi\ncase "$1" in\n  format)'))

        run = shared_run("glinter-fails", prepare=plant)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: glinter$")


ERLANG_ENTRY = """-module('genesis_prime@@main').
-export([run/1]).
run(Module) ->
    Arguments = init:get_plain_arguments(),
    io:format("~w ~p~n", [Module, Arguments]),
    halt(case Arguments of ["fail" | _] -> 7; _ -> 0 end).
"""


@unittest.skipUnless(RUNNABLE and shutil.which("erlc") and shutil.which("erl"), "needs bash, erl and erlc here")
class RunBuiltOnRealErlangTest(unittest.TestCase):
    """run_built on the real erl, against a planted entry module `genesis_prime@@main`:
    the module atom and the arguments reach the program as gleam's reach it, and the
    program's exit status is the function's."""

    def run_built(self, *arguments: str) -> subprocess.CompletedProcess:
        with tempfile.TemporaryDirectory(prefix="genesis-run-built-") as folder:
            root = Path(folder)
            ebin = root / "build" / "dev" / "erlang" / "genesis_prime" / "ebin"
            ebin.mkdir(parents=True)
            source = root / "genesis_prime@@main.erl"
            source.write_text(ERLANG_ENTRY)
            subprocess.run(["erlc", "-o", str(ebin), str(source)], check=True, capture_output=True)
            function = re.search(r"(?ms)^run_built\(\) \{.*?^\}$", CHECK.read_text())
            assert function, "run_built is defined in ./check"
            return subprocess.run(
                ["bash", "-c", function.group(0) + '\nrun_built "$@"', "run_built", *arguments],
                cwd=root, capture_output=True, text=True,
            )

    def test_the_module_path_and_the_arguments_reach_the_program(self):
        done = self.run_built("tools/table_generator", "check", "--tag", "serial")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(done.stdout, 'tools@table_generator ["check","--tag","serial"]\n')

    def test_a_module_without_a_folder_and_no_arguments_reach_the_program_as_they_are(self):
        done = self.run_built("glinter")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(done.stdout, "glinter []\n")

    def test_the_exit_status_of_the_program_is_the_functions(self):
        self.assertEqual(self.run_built("glinter", "fail").returncode, 7)


def tagged_parts() -> list[tuple[str, str]]:
    """The parts that run the tests of one tag alone, as (part, tag), as the check lists them."""
    found = re.findall(r'(?m)^tagged_parts="([^"]*)"$', CHECK.read_text())
    assert len(found) == 1, found
    return [(part, part.replace("-", "_")) for part in found[0].split()]


def parts_with_a_peak() -> list[str]:
    """The tagged parts whose VM records a literal area peak, as the check lists them."""
    found = re.findall(r'(?m)^tagged_parts_with_a_peak="([^"]*)"$', CHECK.read_text())
    assert len(found) == 1, found
    return found[0].split()


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class TaggedPartTest(unittest.TestCase):
    """The tests that need a VM of their own or the client's whole tables are parts of the
    full check beside gleam-test, one per tag: one run of the tests started with
    `--tag TAG` where the part can run, the test runs that have the other tests skip that
    tag, a failure fails that part and no other, and the fast check runs none of them.
    Each rule is run over every part the check lists in `tagged_parts`."""

    def check_the_part_runs_its_tag_alone_and_the_other_runs_skip_it(self, part: str, tag: str) -> None:
        run = shared_run("world-data-on", client=True, **WORLD_DATA)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.output, r"(?m)^  %s +ok\b" % part)
        runs = {line.split(" GENESIS_TEST_SKIP_SERIAL")[0]: line for line in run.environment.splitlines() if line.startswith("built test")}
        own_run = tag_run(tag)
        variable = "GENESIS_TEST_SKIP_" + tag.upper()
        self.assertIn(variable + "=1", runs[FIRST_RUN])
        for tagged in (SERIAL_RUN, own_run):
            self.assertIn(variable + "=", runs[tagged])
            self.assertNotIn(variable + "=1", runs[tagged])

    def check_the_fast_check_does_not_run_the_part(self, part: str, tag: str) -> None:
        self.assertIn(tag_run(tag), shared_run("world-data-on", client=True, **WORLD_DATA).commands, "the full check runs the part")
        for name, run in (("fast", shared_run("fast", "fast")), ("light", scoped_run("light-only", plant_light_changes))):
            with self.subTest(scope=name):
                self.assertFalse([c for c in run.commands if tag in c], run.commands)
                self.assertNotIn(part, parts_reported(run.output))

    def test_real_tables_part_runs_the_tagged_tests_and_gleam_test_skips_them(self):
        self.check_the_part_runs_its_tag_alone_and_the_other_runs_skip_it("real-tables", "real_tables")

    def test_real_tables_part_is_not_in_the_fast_check(self):
        self.check_the_fast_check_does_not_run_the_part("real-tables", "real_tables")

    def test_every_tagged_part_runs_its_tag_alone_and_the_other_runs_skip_it(self):
        for part, tag in tagged_parts():
            with self.subTest(part=part):
                self.check_the_part_runs_its_tag_alone_and_the_other_runs_skip_it(part, tag)

    def test_the_full_check_runs_the_first_run_the_serial_run_the_client_rows_and_one_run_per_tagged_part(self):
        run = shared_run("world-data-on", client=True, **WORLD_DATA)
        runs = [line.split(" GENESIS_TEST_SKIP_SERIAL")[0] for line in run.environment.splitlines() if line.startswith("built test")]
        self.assertEqual(sorted(runs), sorted(
            [FIRST_RUN, SERIAL_RUN, REAL_PROCESS_RUN, *BOT_MEASURE_RUNS, tag_run("client_rows")] + [tag_run(tag) for _, tag in tagged_parts()]))
        self.assertEqual(
            {line.rpartition(" shard=")[2] for line in run.shard.splitlines() if line.startswith("built test")}, {""},
            "no run of the full check is given a shard")
        self.assertFalse([c for c in run.commands if "chosen_tests" in c], "no run is given a folder of links")

    def test_each_bot_measure_part_runs_its_one_tagged_test_and_every_other_run_skips_both_tags(self):
        skips = ["GENESIS_TEST_SKIP_BOT_MEASURE_EXILE", "GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION"]
        for part, own_run in (("bot-measure-exile", BOT_MEASURE_EXILE_RUN), ("bot-measure-dominion", BOT_MEASURE_DOMINION_RUN)):
            tag = part.replace("-", "_")
            with self.subTest(part=part):
                run = part_run(part + "-run", part)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertRegex(run.output, r"(?m)^  %s +ok\b" % part)
                self.assertEqual([c for c in run.commands if "bot_measure" in c], [own_run], "the part runs its tag once")
                own = [line for line in run.environment.splitlines() if line.startswith(own_run)]
                self.assertEqual(len(own), 1, run.environment)
                for variable in skips:
                    self.assertNotIn(variable + "=1", own[0], "the part's own run skips neither tag")
                self.assertIn("\n%s table\tplanted row\n" % tag, run.output, "the summary shows the table the test printed, though the part passed")
                ran_nothing = part_run(part + "-ran-nothing", part, PLANT_PASSED_BOT_MEASURE="0")
                self.assertEqual(failed_line(self, ran_nothing.output), "check FAILED: " + part)
                self.assertIn("no test tagged %s ran" % tag, ran_nothing.output)
        first = next(line for line in shared_run("full").environment.splitlines() if line.startswith(FIRST_RUN))
        for variable in skips:
            self.assertIn(variable + "=1", first, "the first run of gleam-test skips both halves")

    def test_the_full_parts_hold_bot_measure_exile_and_bot_measure_dominion_and_no_bot_measure(self):
        for variable in ("full_parts", "built_parts"):
            found = re.findall(r'(?m)^%s="([^"]*)"$' % variable, CHECK.read_text())
            self.assertEqual(len(found), 1, found)
            words = found[0].split()
            self.assertNotIn("bot-measure", words, variable)
            self.assertEqual(words.count("bot-measure-exile"), 1, variable)
            self.assertEqual(words.count("bot-measure-dominion"), 1, variable)
            self.assertEqual(words.index("bot-measure-dominion"), words.index("bot-measure-exile") + 1, variable)
        refused = part_run("refused-bot-measure", "bot-measure")
        self.assertEqual(refused.done.returncode, 2, refused.output)
        self.assertEqual(refused.commands, [])

    def test_the_summary_shows_the_lines_a_sweep_part_printed_though_the_part_passed(self):
        for part in ("spell-sweep", "vendor-sweep", "item-sweep", "quest-walk"):
            with self.subTest(part=part):
                prefix = part.replace("-", "_")
                run = part_run_of((part,), True)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertIn(f"\n{prefix} table\tplanted row\n", run.output, "the summary shows the table the sweep's test printed")
                no_client = part_run_of((part,), False)
                self.assertNotIn(f"{prefix} table", no_client.output, "a part that did not run shows no line")

    def test_the_item_sweep_part_runs_with_its_skip_variable_and_log_block(self):
        run = part_run_of(("item-sweep",), True)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertIn("\nitem_sweep table\tplanted row\n", run.output, "the summary shows the table the sweep's test printed")
        part_runs = [line for line in run.environment.splitlines() if line.startswith("built test -- --tag item_sweep")]
        self.assertEqual(len(part_runs), 1, run.environment)
        self.assertIn("GENESIS_TEST_SKIP_ITEM_SWEEP= GENESIS_TEST_SKIP_QUEST_WALK= ", part_runs[0] + " ", "the part's own run does not skip its tag")
        first = part_run_of(("gleam-test", "1/3"), False)
        first_runs = [line for line in first.environment.splitlines() if line.startswith("built test") and "GENESIS_TEST_SKIP_SERIAL=1" in line]
        self.assertTrue(first_runs, first.environment)
        self.assertIn("GENESIS_TEST_SKIP_ITEM_SWEEP=1 GENESIS_TEST_SKIP_QUEST_WALK=1", first_runs[0], "the first run of the gleam-test part skips the item sweep's tests")
        no_client = part_run_of(("item-sweep",), False)
        self.assertNotIn("item_sweep table", no_client.output, "a part that did not run shows no line")

    def test_the_quest_walk_part_runs_with_its_skip_variable_and_log_block(self):
        run = part_run_of(("quest-walk",), True)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertIn("\nquest_walk table\tplanted row\n", run.output, "the summary shows the table the sweep's test printed")
        part_runs = [line for line in run.environment.splitlines() if line.startswith("built test -- --tag quest_walk")]
        self.assertEqual(len(part_runs), 1, run.environment)
        self.assertIn("GENESIS_TEST_SKIP_QUEST_WALK= ", part_runs[0] + " ", "the part's own run does not skip its tag")
        first = part_run_of(("gleam-test", "1/3"), False)
        first_runs = [line for line in first.environment.splitlines() if line.startswith("built test") and "GENESIS_TEST_SKIP_SERIAL=1" in line]
        self.assertTrue(first_runs, first.environment)
        self.assertIn("GENESIS_TEST_SKIP_QUEST_WALK=1", first_runs[0], "the first run of the gleam-test part skips the quest walk's tests")
        no_client = part_run_of(("quest-walk",), False)
        self.assertNotIn("quest_walk table", no_client.output, "a part that did not run shows no line")

    def test_every_tagged_part_is_a_part_of_the_full_check(self):
        for part, _ in tagged_parts():
            self.assertIn(part, EVERY_PART)

    def test_the_fast_check_does_not_run_a_tagged_part(self):
        for part, tag in tagged_parts():
            with self.subTest(part=part):
                self.check_the_fast_check_does_not_run_the_part(part, tag)

    def test_without_the_client_a_tagged_part_is_skipped_and_its_run_never_starts(self):
        run = shared_run("full")
        for part, tag in tagged_parts():
            with self.subTest(part=part):
                self.assertRegex(run.output, r"(?m)^  %s +skipped \(" % part)
                self.assertFalse([c for c in run.commands if "--tag " + tag in c], run.commands)

    def test_without_the_world_database_only_the_world_data_part_is_skipped(self):
        run = shared_run("tokens-on", client=True)
        for part, tag in tagged_parts():
            with self.subTest(part=part):
                if part == "world-data":
                    self.assertRegex(run.output, r"(?m)^  %s +skipped \(" % part)
                    self.assertFalse([c for c in run.commands if "--tag " + tag in c], run.commands)
                else:
                    self.assertRegex(run.output, r"(?m)^  %s +ok\b" % part)
                    self.assertIn(tag_run(tag), run.commands)

    def test_a_failing_tagged_run_fails_that_part_and_no_other(self):
        for part, tag in tagged_parts():
            with self.subTest(part=part):
                def plant(case):
                    executable(case.root / "tools" / "gleam", GLEAM_STUB.replace(
                        'if [ "$1" = test ] &&', 'case "$plain " in "test -- --tag %s "*) exit 1 ;; esac\nif [ "$1" = test ] &&' % tag))

                run = shared_run("%s-fails" % part, client=True, prepare=plant, **WORLD_DATA)
                self.assertNotEqual(run.done.returncode, 0, run.output)
                self.assertRegex(failed_line(self, run.output), r"^check FAILED: %s$" % part)

    def test_a_failure_of_the_other_tests_does_not_fail_a_tagged_part(self):
        def plant(case):
            executable(case.root / "tools" / "gleam", GLEAM_STUB.replace(
                'if [ "$1" = test ] &&', 'case "$*" in "test -- --tag serial"*) exit 1 ;; esac\nif [ "$1" = test ] &&'))

        run = shared_run("serial-fails-with-tagged-parts", client=True, prepare=plant, **WORLD_DATA)
        for part, _ in tagged_parts():
            with self.subTest(part=part):
                self.assertRegex(run.output, r"(?m)^  %s +ok\b" % part)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: gleam-test$")


def plant_report(case: PlantedCheckCase, run: str, tests: list[tuple]) -> None:
    """Plants the report the test run `run` ("workers", "serial", or a tag) writes, as unitest's
    --json-report does: each test is (outcome, module, function, duration in ms), where the
    outcome is "passed" or "skipped"; ("failed" or "timeout", module, function, duration in ms,
    file, line) is a failed one, a timeout with unitest's own kind and message."""
    entries = []
    for test in tests:
        outcome, module, function, milliseconds = test[:4]
        entry = {"module": module, "function": function, "duration_ms": milliseconds}
        if outcome in ("failed", "timeout"):
            file, line = test[4:6]
            entry.update(outcome="failed", file=file, line=line)
            if outcome == "timeout":
                entry.update(kind="timeout", message="Test timed out after 60000ms")
            else:
                entry.update(kind="assert", message="Assertion failed", details="left: 1\nright: 2")
        else:
            entry["outcome"] = outcome
        entries.append(entry)
    Path(str(case.log) + ".report." + run).write_text(json.dumps({"seed": 111, "runtime_ms": 4321, "tests": entries}))


# The modules a planted gleam-test part reports: twelve modules of 1 to 12 s in the run with
# workers (m05_test as two tests of 2.0 and 3.5 s, and a skipped test beside them), and the
# serial run adds 15 s to m01_test and 0.5 s to m02_test.
MODULE_ROWS = [("passed", "m%02d_test" % i, "a_test", i * 1000) for i in range(1, 13) if i != 5] + [
    ("passed", "m05_test", "a_test", 2000),
    ("passed", "m05_test", "another_test", 3500),
    ("skipped", "skipped_test", "a_test", 0),
]
SERIAL_ROWS = [("passed", "m01_test", "a_serial_test", 15000), ("passed", "m02_test", "a_serial_test", 500)]


def planted_modules(case: PlantedCheckCase) -> None:
    plant_report(case, "workers", MODULE_ROWS)
    plant_report(case, "serial", SERIAL_ROWS)


def slowest_modules(output: str) -> tuple[str, list[tuple[str, str]]]:
    """The list's heading line and its (seconds, module) lines, as the summary prints them."""
    lines = output.splitlines()
    heading = [i for i, line in enumerate(lines) if line.startswith("  slowest test modules")]
    if not heading:
        return "", []
    found = []
    for line in lines[heading[0] + 1:]:
        match = re.fullmatch(r"\s+([\d.]+) s\s+(\S+)", line)
        if not match:
            break
        found.append((match.group(1), match.group(2)))
    return lines[heading[0]], found


def slowest_tests(output: str) -> list[tuple[str, str, str]]:
    """The (seconds, module, test) lines of the summary's slowest-tests list, in its order."""
    lines = output.splitlines()
    heading = [i for i, line in enumerate(lines) if line.startswith("  slowest tests")]
    if not heading:
        return []
    found = []
    for line in lines[heading[0] + 1:]:
        match = re.fullmatch(r"\s+([\d.]+) s\s+(\S+)\s+(\S+)", line)
        if not match:
            break
        found.append(match.groups())
    return found


def failed_part_log(output: str, part: str) -> str:
    """What the summary prints under `---- PART ----`, up to the next heading or the end."""
    found = re.search(r"(?ms)^---- %s ----\n(.*?)(?=^---- |\Z)" % re.escape(part), output)
    assert found, output
    return found.group(1)


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class ModuleTimeTest(unittest.TestCase):
    """The gleam-test part's two runs write unitest's JSON report (--json-report), and the
    summary adds the durations in it up per test module and lists the ten slowest (a module's
    tests run side by side, so the sum is the module's test time, not the span it took)."""

    def test_the_first_and_the_serial_run_are_started_with_the_timeout_and_a_report_file_and_no_reporter_option(self):
        run = shared_run("full")
        self.assertIn(FIRST_RUN, run.commands)
        self.assertIn(SERIAL_RUN, run.commands)
        for command in (FIRST_RUN, SERIAL_RUN):
            self.assertIn("--timeout 60000", command)
            self.assertIn("--json-report REPORT", command)
        for command in run.commands:
            for removed in ("--reporter", "--sort", "--module"):
                self.assertNotIn(removed, command)
        paths = test_run_report_paths(run)
        self.assertEqual(len(paths), 2, "one report file for each of the two runs")
        self.assertEqual(len(set(paths)), 2, "each run has a file of its own")
        for path in paths:
            self.assertRegex(path, r"\.json$")

    def test_the_summary_lists_the_ten_slowest_modules_from_the_report_of_both_runs(self):
        run = shared_run("module-times", prepare=planted_modules)
        self.assertEqual(run.done.returncode, 0, run.output)
        heading, found = slowest_modules(run.output)
        self.assertIn("sum of each module's test times", heading)
        self.assertEqual(found, [
            ("16.0", "m01_test"), ("12.0", "m12_test"), ("11.0", "m11_test"), ("10.0", "m10_test"),
            ("9.0", "m09_test"), ("8.0", "m08_test"), ("7.0", "m07_test"), ("6.0", "m06_test"),
            ("5.5", "m05_test"), ("4.0", "m04_test")])

    def test_the_total_test_time_is_the_report_sum_over_the_modules(self):
        run = shared_run("module-times", prepare=planted_modules)
        # The balance of a shard is read from the sum of all its modules, not only the ten printed:
        # 1 to 12 s, m05 as 2.0 + 3.5 s instead of 5, and the serial run's 15.0 + 0.5 s; the
        # skipped test adds no time and its module is not counted.
        self.assertIn("  total test time: 94.0 s in 12 modules", run.output.splitlines())

        def skipped(case):
            plant_report(case, "workers", [("passed", "m01_test", "a_test", 1000), ("skipped", "skipped_test", "a_test", 0)])

        only = shared_run("module-times-skipped", prepare=skipped)
        self.assertEqual(slowest_modules(only.output)[1], [("1.0", "m01_test")])
        self.assertIn("  total test time: 1.0 s in 1 modules", only.output.splitlines())

    def test_a_shard_summary_lists_its_30_slowest_tests_from_the_report(self):
        def plant(case):
            plant_report(case, "workers", [("passed", "m%02d_test" % (i % 7), "t%02d" % i, i * 100 + 5) for i in range(1, 41)])

        found = slowest_tests(shared_run("test-times", prepare=plant).output)
        self.assertEqual(
            found,
            [("%.1f" % ((i * 100 + 5) / 1000), "m%02d_test" % (i % 7), "t%02d" % i) for i in range(40, 10, -1)],
        )

        def few(case):
            plant_report(case, "workers", [("passed", "m01_test", "a", 300), ("passed", "m02_test", "b", 900), ("skipped", "m03_test", "c", 0)])

        self.assertEqual(
            slowest_tests(shared_run("test-times-few", prepare=few).output),
            [("0.9", "m02_test", "b"), ("0.3", "m01_test", "a")],
        )

    def test_a_run_that_wrote_no_report_still_passes_its_part_and_lists_no_times(self):
        run = shared_run("full")
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.output, r"(?m)^  gleam-test +ok\b")
        paths = test_run_report_paths(run)
        self.assertEqual(len(paths), 2, "both runs were asked for a report file")
        self.assertFalse(any(Path(path).exists() for path in paths), "and the planted runs wrote none")
        self.assertEqual(slowest_modules(run.output), ("", []))
        self.assertEqual(slowest_tests(run.output), [])
        self.assertNotIn("total test time", run.output)

    def test_a_run_that_died_before_its_report_is_named_by_the_progress_file(self):
        run = shared_run("died-before-report", PLANT_LISTED_TESTS="1", PLANT_DIES_BEFORE_REPORT="1")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bgleam-test\b")
        log = failed_part_log(run.output, "gleam-test")
        self.assertRegex(log, r"the test run of gleam-test ended with status 1 and wrote no report")
        self.assertRegex(log, r"(?m)^  still running: planted_test:one_that_hung_test \(\d+ s\)$")
        self.assertNotIn("one_that_ended_test", log, "a test that ended is not named")

    def test_a_timed_out_test_is_named_with_its_file_and_line_in_the_failed_parts_log(self):
        run = shared_run("timed-out", prepare=timed_out_report)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"\bgleam-test\b")
        log = failed_part_log(run.output, "gleam-test")
        self.assertIn("timed out: m03_test a_hung_test at test/m03_test.gleam:42 (Test timed out after 60000ms)", log.splitlines())
        self.assertIn("failed: m03_test a_failing_test at test/m03_test.gleam:17 (Assertion failed)", log.splitlines())

    def test_a_failed_part_log_holds_no_passed_test_row(self):
        run = shared_run("timed-out", prepare=timed_out_report)
        log = failed_part_log(run.output, "gleam-test")
        self.assertIn("m03_test", log, "the failed tests are named")
        for passed in ("m01_test", "m12_test", "skipped_test", "a_serial_test"):
            self.assertNotIn(passed, log)


def timed_out_report(case: PlantedCheckCase) -> None:
    """Plants a first run that ends with status 1 and a report of passed, skipped, failed and timed-out tests."""
    plant_report(case, "workers", MODULE_ROWS + [
        ("timeout", "m03_test", "a_hung_test", 60000, "test/m03_test.gleam", 42),
        ("failed", "m03_test", "a_failing_test", 42, "test/m03_test.gleam", 17),
    ])
    plant_report(case, "serial", SERIAL_ROWS)
    executable(case.root / "tools" / "gleam", GLEAM_STUB.replace(
        'if [ "$1" = test ] && [ -n "$PLANT_GLEAM_TEST_SECONDS" ]',
        'case "$*" in *"--workers"*) exit 1 ;; esac\nif [ "$1" = test ] && [ -n "$PLANT_GLEAM_TEST_SECONDS" ]'))


def part_run(key: str, *arguments: str, client: bool = False, prepare=None, timeout: float = 120, **settings: str) -> Run:
    """A planted `./check part ARGUMENTS`, shared by every test that asks for the same key."""
    return shared_run("part-" + key, "part", *arguments, client=client, prepare=prepare, timeout=timeout, **settings)


def gleam_commands(commands: list[str]) -> list[str]:
    """The commands the gleam stub saw, sorted: the format and the build, and each start of the built code."""
    return sorted(c for c in commands if c.startswith(("gleam ", "built ")))


def python_commands(commands: list[str]) -> list[str]:
    """The python3.13 commands the check made, sorted, without the fact checker's lookup of the client's path."""
    return sorted(c for c in commands if c.startswith("python3.13 -I") and not c.endswith("-I -c "))


BUILD = "gleam build --warnings-as-errors"
FORMAT = "gleam format --check src test dev"
PLAYING_LIVE_SUITE_PYTHON = "python3.13 -I -m unittest discover -s .claude/skills/playing-live/scripts -p test_*.py"
CLIENT_SUITE_PYTHON = sorted(
    ["python3.13 -I -m unittest discover -s .claude/skills/decoding-the-client/scripts -p test_*.py", PLAYING_LIVE_SUITE_PYTHON]
)
CLIENT_SUITE_PYTHON_WITH_CLIENT = sorted(
    CLIENT_SUITE_PYTHON + ["python3.13 -I .claude/skills/decoding-the-client/scripts/client_files.py tokens --check"]
)

# Each part of the full check but literal-area, run alone: the arguments, whether the client is
# there, the rows the summary prints (the part and what it needs, in the full check's order), the
# commands of gleam and of the built code, the python commands, and whether a database is made.
# What a part needs is the full check's own order: gleam-build for each part that starts the
# built code (the client-suite part only where the client's rows are read), migrations for squirrel.
PART_RUNS = [
    (("format",), False, ["format"], [FORMAT], [], False),
    (("gleam-build",), False, ["gleam-build"], [BUILD], [], False),
    (("glinter",), False, ["gleam-build", "glinter"], [BUILD, "built run -m glinter"], [], False),
    (
        ("generated-tables",), True, ["gleam-build", "generated-tables"],
        [BUILD, "built run -m tools/table_generator check"], [], False,
    ),
    (("gleam-test", "1/3"), False, ["gleam-build", "gleam-test"], [BUILD, FIRST_RUN, SERIAL_RUN], [], False),
    (("real-process",), True, ["gleam-build", "real-process"], [BUILD, REAL_PROCESS_RUN], [], False),
    (("real-process",), False, ["gleam-build", "real-process"], [BUILD, REAL_PROCESS_RUN], [], False),
    (("bot-measure-exile",), False, ["gleam-build", "bot-measure-exile"], [BUILD, BOT_MEASURE_EXILE_RUN], [], False),
    (("bot-measure-dominion",), False, ["gleam-build", "bot-measure-dominion"], [BUILD, BOT_MEASURE_DOMINION_RUN], [], False),
    (("spell-sweep",), True, ["gleam-build", "spell-sweep"], [BUILD, "built test -- --tag spell_sweep"], [], False),
    (("vendor-sweep",), True, ["gleam-build", "vendor-sweep"], [BUILD, tag_run("vendor_sweep")], [], False),
    (("item-sweep",), True, ["gleam-build", "item-sweep"], [BUILD, "built test -- --tag item_sweep"], [], False),
    (("quest-walk",), True, ["gleam-build", "quest-walk"], [BUILD, tag_run("quest_walk")], [], False),
    (("real-tables",), True, ["gleam-build", "real-tables"], [BUILD, tag_run("real_tables")], [], False),
    (("world-data",), True, ["gleam-build", "world-data"], [BUILD, tag_run("world_data")], [], False),
    (("migrations",), False, ["migrations"], [], [], True),
    (("squirrel",), False, ["gleam-build", "migrations", "squirrel"], [BUILD, "built run -m squirrel check"], [], True),
    (
        ("client-suite",), True, ["gleam-build", "client-suite"], [BUILD, tag_run("client_rows")],
        CLIENT_SUITE_PYTHON_WITH_CLIENT, False,
    ),
    (("client-suite",), False, ["client-suite"], [], CLIENT_SUITE_PYTHON, False),
    (("fact-checker",), False, ["fact-checker"], [], [FACT_CHECKER_COMMAND], False),
]


def part_run_of(arguments: tuple[str, ...], client: bool) -> Run:
    """The shared planted run of one part, with the world database where the part reads it."""
    settings = WORLD_DATA if arguments in (("world-data",), ("spawn-counts",)) else {}
    key = "%s-%s" % ("-".join(arguments).replace("/", "of"), "client" if client else "none")
    return part_run(key, *arguments, client=client, **settings)


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class RealProcessPartTest(unittest.TestCase):
    """The tests tagged `real_process` start a node, a script or a build. They run in a part of
    their own, two at a time, which needs no client: the tests that need it skip themselves."""

    def runs_of(self, run: Run) -> list[str]:
        return [c for c in run.commands if c.startswith("built test")]

    def test_the_real_process_part_runs_only_its_tag_at_two_workers(self):
        for key, client, settings in (("default", True, {}), ("five-workers", True, {"GENESIS_TEST_WORKERS": "5"})):
            with self.subTest(key=key):
                run = part_run("real-process-" + key, "real-process", client=client, **settings)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertRegex(run.output, r"(?m)^  real-process +ok\b")
                self.assertEqual(self.runs_of(run), [REAL_PROCESS_RUN])

    def test_the_first_run_skips_the_real_process_tag(self):
        run = shared_run("full")
        lines = [line for line in run.environment.splitlines() if line.startswith("built test")]
        first = next(line for line in lines if line.startswith(FIRST_RUN))
        self.assertIn("GENESIS_TEST_SKIP_REAL_PROCESS=1 ", first + " ")
        own = [line for line in lines if line.startswith(REAL_PROCESS_RUN)]
        self.assertEqual(len(own), 1, run.environment)
        self.assertNotIn("GENESIS_TEST_SKIP_REAL_PROCESS=1", own[0], "the part's own run does not skip its tag")

    def test_the_real_start_tag_is_the_real_process_tag(self):
        old = re.compile(r'GENESIS_TEST_SKIP_REAL_START|\breal-start\b|--tag real_start\b|"real_start"')
        for path in ("check", ".github/workflows/check.yml", "scripts/workflow/repeat_tests.py", "test/genesis_prime_test.gleam", "test/root/real_start_test.gleam"):
            with self.subTest(path=path):
                self.assertEqual(old.findall((REPOSITORY / path).read_text()), [])
        self.assertIn('unitest.tag("real_process")', (REPOSITORY / "test" / "root" / "real_start_test.gleam").read_text())
        refused = part_run("refused-real-start", "real-start")
        self.assertEqual(refused.done.returncode, 2, refused.output)
        self.assertEqual(refused.commands, [])

    def test_a_real_process_part_that_ran_no_test_fails(self):
        run = part_run("real-process-ran-nothing", "real-process", client=True, PLANT_PASSED_REAL_PROCESS="0")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertEqual(failed_line(self, run.output), "check FAILED: real-process")
        self.assertIn("no test tagged real_process ran", run.output)

    def test_the_real_process_part_does_not_skip_without_the_client(self):
        run = part_run_of(("real-process",), False)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.output, r"(?m)^  real-process +ok\b")
        self.assertEqual(self.runs_of(run), [REAL_PROCESS_RUN])
        full = shared_run("full")
        self.assertIn(REAL_PROCESS_RUN, full.commands, "the full check without the client runs it too")

    def test_the_fast_check_does_not_run_the_real_process_part(self):
        for name, run in (("fast", shared_run("fast", "fast")), ("light", scoped_run("light-only", plant_light_changes))):
            with self.subTest(scope=name):
                self.assertFalse([c for c in run.commands if "real_process" in c], run.commands)
                self.assertNotIn("real-process", parts_reported(run.output))

    def test_a_failing_real_process_run_fails_that_part_and_no_other_and_the_serial_run_does_not_fail_it(self):
        for tag, failed in (("real_process", "real-process"), ("serial", "gleam-test")):
            with self.subTest(tag=tag):
                def plant(case):
                    executable(case.root / "tools" / "gleam", GLEAM_STUB.replace(
                        'if [ "$1" = test ] &&', 'case "$plain " in "test -- --tag %s "*) exit 1 ;; esac\nif [ "$1" = test ] &&' % tag))

                run = shared_run("without-the-client-%s-fails" % tag, prepare=plant)
                self.assertNotEqual(run.done.returncode, 0, run.output)
                self.assertRegex(failed_line(self, run.output), r"^check FAILED: %s$" % failed)


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class PartRunTest(unittest.TestCase):
    """`./check part NAME [K/N]` runs one part of the full check alone, with the setup
    check first, the parts it needs, and the full check's budget, hang handling and
    summary. It decides no scope and runs no branch-current."""

    def test_a_part_run_runs_the_part_and_the_parts_it_needs_and_no_other(self):
        for arguments, client, rows, gleam, python, database in PART_RUNS:
            with self.subTest(part=arguments, client=client):
                run = part_run_of(arguments, client)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertEqual(parts_reported(run.output), rows, run.output)
                self.assertEqual(gleam_commands(run.commands), sorted(gleam), run.commands)
                self.assertEqual(python_commands(run.commands), sorted(python), run.commands)
                made_a_database = any("create database" in c or "drop database" in c for c in run.commands)
                self.assertEqual(made_a_database, database, run.commands)
                shown = " ".join(arguments)
                self.assertRegex(run.output, r"(?m)^check passed \(part %s\), wall time \d+s, budget \d+s$" % re.escape(shown))
        self.assertRegex(part_run_of(("gleam-test", "1/3"), False).done.stdout, r"(?m)^  gleam-test seeds: 111 222$")

    def test_a_part_run_that_names_no_part_or_a_bad_shard_is_refused_with_the_usage_and_runs_nothing(self):
        for arguments in (
            (), ("nonesuch",), ("literal-area",), ("gap-tests",), ("code-rule-tests",), ("registry-tests",), ("quick-python",), ("format", "1/3"), ("gleam-test",), ("gleam-test", "0/3"),
            ("gleam-test", "4/3"), ("gleam-test", "a/b"), ("gleam-test", "1/0"), ("gleam-test", "1/3", "x"),
        ):
            with self.subTest(arguments=arguments):
                run = part_run("refused-" + "-".join(arguments).replace("/", "of"), *arguments)
                self.assertEqual(run.done.returncode, 2, run.output)
                self.assertIn("usage", run.output.lower())
                self.assertEqual(run.commands, [])
                self.assertNotIn("setup check passed", run.output)
        # The forms the usage names are not refused.
        for arguments in (("format",), ("gleam-test", "1/3")):
            with self.subTest(arguments=arguments):
                run = part_run_of(arguments, False)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertNotIn("usage", run.output.lower())

    def test_a_part_that_another_part_runs_as_a_prerequisite_has_no_leg_of_its_own(self):
        needed = {
            prerequisite
            for arguments, _client, rows, *_ in PART_RUNS
            for prerequisite in rows
            if prerequisite not in arguments and prerequisite != "gleam-build"
        }
        self.assertEqual(needed, {"migrations"}, "squirrel's own run holds the one part that a part runs first, besides the build")
        leg_words = {word for name, _fast in workflow_legs() for word in name.split()}
        for part in needed:
            self.assertNotIn(part, leg_words, "%s runs inside the leg of the part that needs it" % part)
            self.assertIn((part,), [row[0] for row in PART_RUNS], "but it still runs alone as ./check part " + part)

    def test_a_failing_format_fails_the_merged_leg_and_the_fact_checker_still_runs(self):
        # The leg of CI that holds both: ./check part format fact-checker. A format error only warns
        # (rule 1576), so the failing format here is one that hangs, which the check fails by name.
        run = shared_run(
            "merged-leg-format-hangs", "part", "format", "fact-checker",
            hang=lambda seconds: dict(PLANT_FORMAT_SECONDS=seconds), timeout=40, GENESIS_CHECK_BUDGET_SECONDS="2",
        )
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: format hung")
        self.assertRegex(run.output, r"(?m)^  fact-checker +ok\b")
        self.assertEqual(python_commands(run.commands), [FACT_CHECKER_COMMAND], "the fact checker ran")
        self.assertEqual(run.left_running, [], "the planted sleep is still running")
        passing = part_run("format-and-fact-checker", "format", "fact-checker")
        self.assertEqual(passing.done.returncode, 0, passing.output)
        self.assertEqual(parts_reported(passing.output), ["format", "fact-checker"], passing.output)
        self.assertRegex(passing.output, r"(?m)^check passed \(part format fact-checker\), wall time \d+s, budget \d+s$")
        self.assertEqual(gleam_commands(passing.commands), [FORMAT], "no other part ran")

    def test_a_part_run_starts_with_the_setup_check_and_a_failing_setup_check_runs_no_part(self):
        self.assertIn("setup check passed", part_run_of(("glinter",), False).output)
        run = part_run("setup-fails", "glinter", PLANT_SETUP_FAILS="1")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertIn("check FAILED: the setup check failed", run.output)
        self.assertEqual(run.commands, [], "no part ran")

    def test_a_check_that_ends_while_the_watchdog_is_starting_leaves_no_process_holding_its_output(self):
        # The check's output pipe stays open while any process it started lives on. The
        # setup check fails at once, so the check ends before the watchdog has started its
        # sleep; a slow `date` keeps the watchdog from starting it, and a `ps` that
        # answers late lets it start between the snapshot of what to stop and the kill.
        def plant_slow_date_and_ps(case):
            tools = case.root / "tools"
            executable(tools / "date", '#!/bin/sh\n/bin/sleep 0.3\nexec /bin/date "$@"\n')
            executable(tools / "ps", '#!/bin/sh\n/bin/ps "$@"\n/bin/sleep 0.6\n')

        run = part_run("setup-fails-watchdog-starting", "glinter", prepare=plant_slow_date_and_ps, timeout=30, PLANT_SETUP_FAILS="1")
        self.assertIn("check FAILED: the setup check failed", run.output)

    def test_a_part_run_ignores_the_scope_and_does_not_run_branch_current(self):
        branches = (
            ("guidance-only", plant_light_changes),
            ("behind-origin-main", lambda case: advance_origin_main(case, 2)),
        )
        for name, prepare in branches:
            with self.subTest(branch=name):
                run = part_run("scope-" + name, "glinter", client=True, prepare=prepare)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertRegex(scope_line(run.output), r"^scope: part glinter\b")
                self.assertEqual(parts_reported(run.output), ["gleam-build", "glinter"], run.output)
                self.assertIn("built run -m glinter", run.commands)

    def test_a_failed_prerequisite_fails_the_run_naming_it_and_skips_the_part(self):
        def build_fails(case):
            executable(case.root / "tools" / "gleam", GLEAM_STUB.replace("build) exit 0", "build) exit 1"))

        run = part_run("build-fails-glinter", "glinter", prepare=build_fails)
        self.assertEqual(failed_line(self, run.output), "check FAILED: gleam-build")
        self.assertRegex(run.output, r"(?m)^  glinter +skipped \(a part it needs failed: gleam-build\)")
        self.assertNotIn("built run -m glinter", run.commands)
        # The client-suite part runs its scripts' tests beside the build, and with the client it fails
        # when the build did, saying the client's rows were not checked.
        run = part_run("build-fails-client-suite-client", "client-suite", client=True, prepare=build_fails)
        self.assertEqual(failed_line(self, run.output), "check FAILED: gleam-build, client-suite")
        self.assertIn("the committed client rows were not checked: gleam-build failed", run.output)
        self.assertEqual(python_commands(run.commands), CLIENT_SUITE_PYTHON_WITH_CLIENT)
        # Without the client it needs no build, so it passes whatever the build does.
        run = part_run("build-fails-client-suite-none", "client-suite", prepare=build_fails)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertEqual(gleam_commands(run.commands), [])

    def test_a_failed_part_fails_the_run_naming_only_that_part(self):
        # a format error only warns (WarnOnlyPartsTest), so it passes the part run
        run = part_run(
            "format-error", "format",
            prepare=lambda case: (case.repository / "src" / "planted.gleam").write_text("// PLANTED_FORMAT_ERROR\n"))
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.output, r"(?m)^check WARNING: rule format\b")

        def tagged_run_fails(case):
            executable(case.root / "tools" / "gleam", GLEAM_STUB.replace(
                'if [ "$1" = test ] &&', 'if [ "$plain" = "test -- --tag real_tables" ]; then exit 1; fi\nif [ "$1" = test ] &&'))

        run = part_run("real-tables-fails", "real-tables", client=True, prepare=tagged_run_fails)
        self.assertEqual(failed_line(self, run.output), "check FAILED: real-tables")

    def test_a_part_run_without_the_client_skips_the_part_the_way_the_full_check_does(self):
        for part in ("generated-tables", "spell-sweep", "vendor-sweep", "item-sweep", "quest-walk", "real-tables", "world-data"):
            with self.subTest(part=part):
                run = part_run("no-client-" + part, part)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertRegex(run.output, r"(?m)^  %s +skipped \(" % part)
                self.assertFalse([c for c in run.commands if "--tag" in c or "table_generator" in c], run.commands)
        run = part_run_of(("client-suite",), False)
        self.assertEqual(python_commands(run.commands), CLIENT_SUITE_PYTHON)
        self.assertFalse([c for c in run.commands if "--tag client_rows" in c], run.commands)

    def test_check_discovers_the_playing_live_python_tests(self):
        # The playing-live scripts' tests (report_xml.py, session_character.py) are part of what the
        # client-suite part runs, with the client and without it.
        for client in (False, True):
            with self.subTest(client=client):
                run = part_run_of(("client-suite",), client)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertIn(PLAYING_LIVE_SUITE_PYTHON, python_commands(run.commands))

    def test_the_squirrel_part_run_makes_the_migrated_database_first_and_drops_it(self):
        run = part_run_of(("squirrel",), False)
        self.assertEqual(run.done.returncode, 0, run.output)
        commands = run.commands
        created = next(i for i, c in enumerate(commands) if "create database" in c)
        migrated = next(i for i, c in enumerate(commands) if c.startswith("psql") and "schema_migration" in c)
        squirrel = commands.index("built run -m squirrel check")
        dropped = next(i for i, c in enumerate(commands) if "drop database" in c)
        self.assertLess(created, migrated)
        self.assertLess(migrated, squirrel)
        self.assertLess(squirrel, dropped)
        name = re.search(r'create database "([^"]+)"', commands[created]).group(1)
        urls = [line for line in run.url.splitlines() if line.startswith("built run -m squirrel check ")]
        self.assertEqual([line.rpartition("/")[2] for line in urls], [name], "squirrel is given the database that was migrated")
        self.assertIn(name, commands[dropped])

    def test_a_part_run_reports_the_literal_area_of_its_own_runs_only(self):
        expected = {
            ("gleam-test", "1/3"): ["literal area: peak"],
            ("real-tables",): ["literal area of the real-tables run: peak"],
            ("world-data",): ["literal area of the world-data run: peak"],
            ("glinter",): [],
            ("real-process",): [],
        }
        for arguments, lines in expected.items():
            with self.subTest(part=arguments):
                run = part_run_of(arguments, True)
                self.assertEqual(run.done.returncode, 0, run.output)
                printed = [line.strip() for line in run.output.splitlines() if line.strip().startswith("literal area")]
                self.assertEqual(len(printed), len(lines), run.output)
                for line, text in zip(lines, printed):
                    self.assertTrue(text.startswith(line), text)
                self.assertNotIn("check WARNING", run.output, "no warning about a run that was not made")
        limit = REGION * literal_limit_percent() // 100
        run = part_run("literal-over", "gleam-test", "1/3", PLANT_LITERAL_PEAK=str(limit + 1))
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertIn("check WARNING: literal area over %d%% of its region" % literal_limit_percent(), run.output)


def part_limits() -> list[tuple[str, int, list[str], str]]:
    """The rows of the check's table of part limits, as (part, the ms the row's tests may take,
    the tests, reason). A part may have two rows."""
    found = re.findall(r"(?ms)^part_limits='([^']*)'", CHECK.read_text())
    assert len(found) == 1, found
    return [
        (row[0], int(row[1]), row[2].split(","), row[3])
        for row in (line.split(" ", 3) for line in found[0].splitlines())
    ]


def highest_limits() -> dict[str, int]:
    """The --timeout of each part with a row: the highest number of its rows."""
    highest: dict[str, int] = {}
    for part, limit, *_ in part_limits():
        highest[part] = max(limit, highest.get(part, 0))
    return highest


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class PartLimitTest(unittest.TestCase):
    """A part whose whole job is one long measure ends its tests at a limit of its own."""

    def test_a_part_that_runs_a_whole_measure_ends_its_tests_at_its_own_named_limit(self):
        rows = part_limits()
        self.assertEqual(
            [part for part, *_ in rows],
            ["bot-measure-exile", "bot-measure-dominion", "vendor-sweep", "quest-walk", "quest-walk",
             "client-suite", "world-data", "spawn-counts", "real-process"],
        )
        for part, limit, tests, reason in rows:
            self.assertGreaterEqual(limit, 60000, part)
            self.assertGreater(len(reason), 20, "%s names its reason" % part)
            self.assertTrue(tests and all(test.endswith("_test") for test in tests), "%s names its tests: %s" % (part, tests))
        limits = highest_limits()
        ran = set()
        for arguments, client, *_ in [*PART_RUNS, (("spawn-counts",), True)]:
            part = arguments[0]
            run = part_run_of(arguments, client)
            tests = [c for c in run.commands if c.startswith("built test")]
            ran.update([part] if tests else [])
            logged = [line.rsplit(" limit=", 1)[1] for line in run.limits.splitlines()]
            if limits.get(part, 60000) == 60000:
                self.assertEqual(logged, [], "%s keeps the runner's 60 s" % part)
                for command in tests:
                    if part in limits:
                        self.assertEqual(command.count("--timeout 60000"), 1, command)
                    else:
                        self.assertTrue("--timeout" not in command or "--timeout 60000" in command, command)
            else:
                self.assertEqual(logged, [str(limits[part])] * len(tests), run.limits)
        self.assertTrue(set(limits) <= ran, "each limited part ran: %s" % sorted(ran))


# The parts with a row in part_limits: the part, the name its planted report and times go by (its
# tag, or "workers" for spawn-counts, whose runs name a test each), whether the run needs the
# client, its settings.
LIMITED_PARTS = [
    ("bot-measure-exile", "bot_measure_exile", False, {}),
    ("bot-measure-dominion", "bot_measure_dominion", False, {}),
    ("vendor-sweep", "vendor_sweep", True, {}),
    ("quest-walk", "quest_walk", True, {}),
    ("client-suite", "client_rows", True, {}),
    ("world-data", "world_data", True, WORLD_DATA),
    ("spawn-counts", "workers", True, WORLD_DATA),
    ("real-process", "real_process", False, {}),
]


def plant_times(case: PlantedCheckCase, run: str, times: list[tuple]) -> None:
    """Plants the own times the test run `run` writes, each (module, function, ms), as
    test/tools/owned_test.gleam writes them."""
    Path(str(case.log) + ".times." + run).write_text("".join("%s %s %d\n" % time for time in times))


def planted_run(
    key: str, *arguments: str, name: str = "workers", report=None, rerun=None, times=(), rerun_times=(),
    client: bool = False, prepare=None, **settings: str,
) -> Run:
    """A planted `./check part ARGUMENTS` whose run `name` reports `report` with the own `times`, and
    whose rerun, when one is made, reports `rerun` with `rerun_times`."""
    def plant(case):
        if report is not None:
            plant_report(case, name, report)
        if rerun is not None:
            plant_report(case, "rerun", rerun)
        plant_times(case, name, times)
        plant_times(case, "rerun", rerun_times)
        if prepare:
            prepare(case)

    return part_run("alone-" + key, *arguments, client=client, prepare=plant, **settings)


def limited_part_run(part: str, key: str, tests: list[tuple], rerun: list[tuple] | None = None) -> Run:
    """A planted run of a part with a row in part_limits whose report lists `tests`."""
    name, client, settings = next((name, client, settings) for of, name, client, settings in LIMITED_PARTS if of == part)
    return planted_run("slow-%s-%s" % (part, key), part, name=name, report=tests, rerun=rerun, client=client, **settings)


def reruns(run: Run) -> list[str]:
    """The commands of the run that name tests again with one worker."""
    return [c for c in run.commands if c.startswith("built test") and "--workers 1 " in c and " --test " in c]


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class PartReportTest(unittest.TestCase):
    """A part with a limit of its own writes the runner's JSON report, and its limit covers a whole
    part, so it must not hide a test that slowed down: a test no row names is held to 20 s, or to 60 s in world-data."""

    def test_each_part_with_a_limit_of_its_own_is_given_a_report_file(self):
        for part, tag, client, settings in LIMITED_PARTS:
            with self.subTest(part=part):
                run = part_run_of((part,), client)
                asked = " --test " if part == "spawn-counts" else "--tag %s" % tag
                tests = [c for c in run.commands if c.startswith("built test") and asked in c]
                if part == "spawn-counts":
                    # Its two counts by name, and the zone tests' file.
                    tests = [c for c in run.commands if c.startswith("built test")]
                self.assertEqual(len(tests), 3 if part == "spawn-counts" else 1, run.commands)
                for command in tests:
                    self.assertIn("--json-report REPORT", command)

    def test_a_test_over_60_seconds_that_its_part_does_not_name_fails_the_part_and_is_named(self):
        slow = [("passed", "unnamed_test", "a_slow_test", 60001)]
        for part, *_ in LIMITED_PARTS:
            with self.subTest(part=part):
                run = limited_part_run(part, "unnamed", slow, rerun=slow)
                self.assertNotEqual(run.done.returncode, 0, run.output)
                self.assertEqual(failed_line(self, run.output), "check FAILED: " + part)
                self.assertIn("unnamed_test a_slow_test took 60001 ms", run.output)

    def test_a_test_at_60_seconds_or_one_the_part_names_passes_the_part(self):
        for part, *_ in LIMITED_PARTS:
            with self.subTest(part=part):
                at = limited_part_run(part, "at", [("passed", "at_test", "a_test", 60000)],
                                      rerun=[("passed", "at_test", "a_test", 100)])
                self.assertEqual(at.done.returncode, 0, at.output)
        for number, (part, limit, tests, _) in enumerate(part_limits()):
            with self.subTest(part=part, limit=limit):
                named = limited_part_run(part, "named-%d" % number, [("passed", "named_test", tests[0], limit)])
                self.assertEqual(named.done.returncode, 0, named.output)

    def test_a_test_named_for_another_part_does_not_pass_in_this_one(self):
        rows = {part: tests for part, _, tests, _ in part_limits()}
        slow = [("passed", "named_test", rows["vendor-sweep"][0], 120000)]
        run = limited_part_run("world-data", "of-another", slow, rerun=slow)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertIn(rows["vendor-sweep"][0] + " took 120000 ms", run.output)


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class SlowAloneTest(unittest.TestCase):
    """A test over 20 s in a part's run is run again alone, and fails its part only when it is still
    over 20 s alone: 60 s in world-data, whose whole-table sweeps no pull request waits for."""

    def test_a_test_over_20_s_in_the_report_is_run_again_alone_with_one_worker(self):
        cases = [
            # (case, the part, its run's name, client, settings, the report, the tests run again)
            ("a shard's run", ("gleam-test", "2/3"), "workers", False, {},
             [("passed", "m01_test", "a_test", 100), ("passed", "m02_test", "a_slow_test", 20001)],
             ["m02_test.a_slow_test"]),
            ("a tag part", ("real-process",), "real_process", False, {},
             [("passed", "m01_test", "a_slow_test", 25000)], ["m01_test.a_slow_test"]),
            ("93 s in a part whose limit is higher", ("world-data",), "world_data", True, WORLD_DATA,
             [("passed", "m01_test", "a_slow_test", 93000)], ["m01_test.a_slow_test"]),
            ("61 s in world-data", ("world-data",), "world_data", True, WORLD_DATA,
             [("passed", "m01_test", "a_slow_test", 61000), ("passed", "m02_test", "a_sweep_test", 59000)],
             ["m01_test.a_slow_test"]),
            ("21 s in a shard", ("gleam-test", "2/3"), "workers", False, {},
             [("passed", "m01_test", "a_slow_test", 21000)], ["m01_test.a_slow_test"]),
            ("two slow tests of one run", ("gleam-test", "1/3"), "workers", False, {},
             [("passed", "m01_test", "a_slow_test", 25000), ("passed", "m02_test", "another_test", 30000)],
             ["m01_test.a_slow_test", "m02_test.another_test"]),
        ]
        for number, (case, part, name, client, settings, report, expected) in enumerate(cases):
            with self.subTest(case):
                passing = [("passed", *test.split("."), 100) for test in expected]
                run = planted_run("again-%d" % number, *part, name=name, report=report, rerun=passing,
                                  client=client, **settings)
                self.assertEqual(run.done.returncode, 0, run.output)
                again = reruns(run)
                self.assertEqual([re.findall(r" --test (\S+)", command) for command in again],
                                 [[test] for test in expected], "one VM for each test, one after the other")
                self.assertRegex(run.output, r"(?m)^rerun: %s: %d test\(s\) run again, each alone" % (part[0], len(expected)))
                for command in again:
                    self.assertEqual(re.findall(r"--workers (\S+)", command), ["1"], command)
                    self.assertEqual(command.count("--json-report"), 1, command)
                    if name != "workers":
                        self.assertIn("--tag " + name, command, "a tag part keeps its tag, and with it its loads")
                    given = [line for line in run.shard.splitlines() if line.startswith(command + " shard=")]
                    self.assertEqual(given, [command + " shard="], "the rerun is given no shard, so it skips none of its tests")
        with self.subTest("20,000 ms"):
            run = planted_run("again-at-20", "gleam-test", "2/3", report=[("passed", "m01_test", "a_test", 20000)])
            self.assertEqual(run.done.returncode, 0, run.output)
            self.assertEqual(reruns(run), [], run.commands)
        with self.subTest("the report of each rerun is kept beside the run's"):
            with tempfile.TemporaryDirectory() as kept:
                run = planted_run("again-kept", "gleam-test", "2/3",
                                  report=[("passed", "m01_test", "a_slow_test", 25000), ("passed", "m02_test", "another_test", 25000)],
                                  rerun=[("passed", "m01_test", "a_slow_test", 100), ("passed", "m02_test", "another_test", 100)],
                                  CHECK_REPORT_DIR=kept)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertEqual(len(list(Path(kept).glob("*.json"))), 3, list(Path(kept).iterdir()))
                self.assertEqual(len(list(Path(kept).glob("*.json.times"))), 3, "and the own times of each beside it")

    def test_a_test_under_20_s_alone_passes_the_part_and_prints_both_times(self):
        slow = [("passed", "m01_test", "a_slow_test", 25000)]
        cases = [
            ("judged by its report time", [("passed", "m01_test", "a_slow_test", 4000)], []),
            ("judged by its own time alone", [("passed", "m01_test", "a_slow_test", 30000)],
             [("m01_test", "a_slow_test", 4000)]),
        ]
        for number, (case, rerun, own) in enumerate(cases):
            with self.subTest(case):
                run = planted_run("under-%d" % number, "gleam-test", "2/3", report=slow, rerun=rerun, rerun_times=own)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertRegex(run.output, r"(?m)^rerun: gleam-test: m01_test a_slow_test took 25000 ms in the run and 4000 ms alone$")
                self.assertRegex(run.output, r"(?m)^rerun: gleam-test: 1 test\(s\) run again, each alone in its own VM, in \d+ s together, VM starts and loads included$")
        with self.subTest("59 s alone in world-data"):
            run = limited_part_run("world-data", "at-59-alone", [("passed", "m01_test", "a_sweep_test", 61000)],
                                   rerun=[("passed", "m01_test", "a_sweep_test", 59000)])
            self.assertEqual(run.done.returncode, 0, run.output)
            self.assertIn("rerun: world-data: m01_test a_sweep_test took 61000 ms in the run and 59000 ms alone", run.output)
        with self.subTest("68 s in the report and 0.2 s of its own"):
            run = planted_run("under-own", "gleam-test", "2/3", report=[("passed", "m01_test", "a_test", 68000)],
                              times=[("m01_test", "a_test", 200)])
            self.assertEqual(run.done.returncode, 0, run.output)
            self.assertEqual(reruns(run), [], run.commands)

    def test_a_test_still_over_20_s_alone_fails_the_part_naming_both_times(self):
        run = planted_run("still-slow", "gleam-test", "2/3", report=[("passed", "m01_test", "a_slow_test", 25000)],
                          rerun=[("passed", "m01_test", "a_slow_test", 21000)])
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertEqual(failed_line(self, run.output), "check FAILED: gleam-test")
        self.assertIn("too slow: m01_test a_slow_test took 25000 ms in the run and 21000 ms alone, over the 20000 ms", run.output)
        with self.subTest("61 s alone in world-data"):
            run = limited_part_run("world-data", "at-61-alone", [("passed", "m01_test", "a_sweep_test", 62000)],
                                   rerun=[("passed", "m01_test", "a_sweep_test", 61000)])
            self.assertNotEqual(run.done.returncode, 0, run.output)
            self.assertIn("too slow: m01_test a_sweep_test took 62000 ms in the run and 61000 ms alone, over the 60000 ms", run.output)

    def test_a_test_that_part_limits_names_is_not_run_again(self):
        self.assertEqual({part for part, *_ in part_limits()}, {part for part, *_ in LIMITED_PARTS}, "each part with a row is a case here")
        for number, (part, limit, tests, _) in enumerate(part_limits()):
            with self.subTest(part=part, limit=limit):
                # Over the time of every part, and not over the row's number.
                report = [("passed", "named_test", test, min(limit, 60001)) for test in tests]
                # spawn-counts counts one passed test in each of its runs.
                if part == "spawn-counts":
                    report = report[:1]
                run = limited_part_run(part, "not-again-%d" % number, report)
                self.assertEqual(run.done.returncode, 0, run.output)
                self.assertEqual(reruns(run), [], run.commands)

    def test_a_rerun_that_finds_no_test_fails_the_part(self):
        slow = [("passed", "m01_test", "a_slow_test", 25000)]
        cases = [
            ("no report", None),
            ("a report without the test", [("passed", "m02_test", "another_test", 100)]),
            ("the test skipped", [("skipped", "m01_test", "a_slow_test", 0)]),
        ]
        for number, (case, rerun) in enumerate(cases):
            with self.subTest(case):
                run = planted_run("finds-none-%d" % number, "gleam-test", "2/3", report=slow, rerun=rerun)
                self.assertNotEqual(run.done.returncode, 0, run.output)
                self.assertEqual(failed_line(self, run.output), "check FAILED: gleam-test")
                self.assertIn("too slow: m01_test a_slow_test took 25000 ms in the run, and the rerun did not run it", run.output)

    def test_a_rerun_of_a_run_by_file_names_its_one_test_and_no_file(self):
        # The zone tests run by their file, and the runner refuses a file beside --test.
        slow = [("passed", "priv/zone_places_test", "a_load_test", 25000)]
        run = limited_part_run("spawn-counts", "by-file", slow, rerun=[("passed", "priv/zone_places_test", "a_load_test", 100)])
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertTrue(reruns(run), run.commands)
        for command in reruns(run):
            self.assertNotIn(" test/priv/zone_places_test.gleam", command)

    def test_a_rerun_that_dies_names_only_the_tests_of_its_own_vm(self):
        slow = [("passed", "m01_test", "a_slow_test", 25000), ("passed", "m02_test", "another_test", 25000)]
        run = planted_run("dies", "gleam-test", "2/3", report=slow, PLANT_LISTED_TESTS="1", PLANT_GLEAM_TEST_ABORTS="KILL")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertEqual(len(reruns(run)), 2, run.commands)
        named = [line for line in run.output.splitlines() if re.match(r" *alone\| .*still running: ", line)]
        self.assertEqual(len(named), 2, "each of the two VMs had one test running: %s" % named)

    def test_a_report_or_times_that_cannot_be_read_fail_the_part(self):
        report = [("passed", "m01_test", "a_test", 100)]
        cases = [
            ("a report cut short", ".report.workers", '{"seed": 111, "tests": [{"module"'),
            ("a line of the times cut short", ".times.workers", "m01_test a_test 100\nm01_test a_te"),
        ]
        for number, (case, file, text) in enumerate(cases):
            with self.subTest(case):
                run = planted_run("unread-%d" % number, "gleam-test", "2/3", report=report,
                                  prepare=lambda planted: Path(str(planted.log) + file).write_text(text))
                self.assertNotEqual(run.done.returncode, 0, run.output)
                self.assertIn("unread: no test can be read from the report of the part gleam-test", run.output)

    def test_the_rerun_leaves_the_literal_peak_of_the_run_it_follows(self):
        peak = 200 * 1024 * 1024
        run = planted_run("peak", "gleam-test", "1/3", report=[("passed", "m01_test", "a_slow_test", 25000)],
                          rerun=[("passed", "m01_test", "a_slow_test", 100)],
                          PLANT_LITERAL_PEAK=str(peak), PLANT_RERUN_LITERAL_PEAK="1048576")
        self.assertEqual(run.done.returncode, 0, run.output)
        again = reruns(run)
        self.assertEqual(len(again), 1, run.commands)
        self.assertIn(again[0] + " peak_file=", run.peak.splitlines(), "the rerun is given no peak file")
        self.assertIn("literal area: peak 200 MiB", run.output)

    def test_a_named_test_over_the_number_of_its_own_row_fails_the_part(self):
        def plant_rows(case):
            check = case.repository / "check"
            rows = ("part_limits='world-data 450000 a_long_test a planted measure of the long row\n"
                    "world-data 60000 a_short_test a planted measure of the short row'")
            changed, count = re.subn(r"(?ms)^part_limits='[^']*'", lambda _: rows, check.read_text())
            assert count == 1
            check.write_text(changed)

        for name, fails in (("a_short_test", True), ("a_long_test", False)):
            with self.subTest(name):
                run = planted_run("row-" + name, "world-data", name="world_data",
                                  report=[("passed", "m01_test", name, 60001)], client=True, prepare=plant_rows, **WORLD_DATA)
                self.assertEqual(reruns(run), [], run.commands)
                self.assertEqual(run.limits.splitlines(), [tag_run("world_data") + " limit=450000"], "the highest number of the part's rows")
                if fails:
                    self.assertNotEqual(run.done.returncode, 0, run.output)
                    self.assertIn("too slow: m01_test a_short_test took 60001 ms in the part world-data, over the 60000 ms of its row in part_limits", run.output)
                else:
                    self.assertEqual(run.done.returncode, 0, run.output)


def planted_report_passing(case: PlantedCheckCase) -> None:
    """Plants a report of one passed test for the run with workers, as a shard's first run writes."""
    plant_report(case, "workers", [("passed", "m01_test", "a_test", 100)])


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class ShardTest(unittest.TestCase):
    """`./check part gleam-test K/N` runs the tests of one of N shards: the first run and the
    serial run are given the shard as GENESIS_TEST_SHARD=K/N, and the run itself decides
    which modules it runs (test/tools/test_shard.gleam holds the rule and its tests, owned_test.run
    applies it). No folder of symlinks is made."""

    def shard_given(self, run: Run) -> dict[str, str]:
        """The GENESIS_TEST_SHARD each start of the tests was given, by the run's command."""
        given = {}
        for line in run.shard.splitlines():
            command, _, shard = line.rpartition(" shard=")
            if command.startswith("built test"):
                given[command] = shard
        return given

    def test_the_heavy_modules_spread_over_the_gleam_test_shards_within_ten_percent_of_the_mean_of_their_seconds(self):
        # The placement is the code's: its test (test/tools/test_shard_test.gleam) runs it and pins the seconds of
        # heavy modules it gives each shard, and `hashed_loads` holds the seconds of the hashed modules the heavy
        # ones are placed on top of. This test adds the two as the files hold them, so it has no placement of its own.
        placement_test = (REPOSITORY / "test" / "tools" / "test_shard_test.gleam").read_text()
        pinned = re.search(r"float\.to_precision\(_, 1\)\)\s*==\s*\[([0-9., ]+)\]", placement_test)
        self.assertIsNotNone(pinned, "the placement test pins the seconds of heavy modules on each of three shards")
        heavy = [float(seconds) for seconds in pinned.group(1).split(",")]
        source = (REPOSITORY / "test" / "tools" / "test_shard.gleam").read_text()
        hashed_row = re.search(r"fn hashed_loads\(count: Int\).*?\b3 -> \[([0-9., ]+)\]", source, re.S)
        self.assertIsNotNone(hashed_row, "hashed_loads holds the seconds of the hashed modules on each of three shards")
        hashed = [float(seconds) for seconds in hashed_row.group(1).split(",")]
        self.assertEqual(len(heavy), 3)
        self.assertEqual(len(hashed), 3)
        loads = [first + second for first, second in zip(heavy, hashed)]
        mean = sum(loads) / len(loads)
        for shard, load in enumerate(loads, 1):
            self.assertLessEqual(abs(load - mean) / mean, 0.10, "shard %d holds %.1f s of a mean %.1f s: %s" % (shard, load, mean, loads))

    def test_a_shard_run_gives_its_number_and_count_to_the_first_run_and_the_serial_run_and_no_other_run(self):
        run = part_run("shard-2of3-passing", "gleam-test", "2/3", prepare=planted_report_passing)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertEqual(self.shard_given(run), {FIRST_RUN: "2/3", SERIAL_RUN: "2/3"})
        skips = {line.split(" GENESIS_TEST_SKIP_SERIAL")[0]: line for line in run.environment.splitlines() if line.startswith("built test")}
        self.assertIn(
            "GENESIS_TEST_SKIP_SERIAL=1 GENESIS_TEST_SKIP_WORLD_DATA=1 GENESIS_TEST_SKIP_REAL_PROCESS=1 GENESIS_TEST_SKIP_BOT_MEASURE_EXILE=1 GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION=1 GENESIS_TEST_SKIP_CLIENT_ROWS=1 GENESIS_TEST_SKIP_REAL_TABLES=1 GENESIS_TEST_SKIP_SPELL_SWEEP=1 GENESIS_TEST_SKIP_VENDOR_SWEEP=1 GENESIS_TEST_SKIP_ITEM_SWEEP=1 GENESIS_TEST_SKIP_QUEST_WALK=1",
            skips[FIRST_RUN])
        self.assertIn(
            "GENESIS_TEST_SKIP_SERIAL= GENESIS_TEST_SKIP_WORLD_DATA= GENESIS_TEST_SKIP_REAL_PROCESS= GENESIS_TEST_SKIP_BOT_MEASURE_EXILE= GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION= GENESIS_TEST_SKIP_CLIENT_ROWS= GENESIS_TEST_SKIP_REAL_TABLES= GENESIS_TEST_SKIP_SPELL_SWEEP= GENESIS_TEST_SKIP_VENDOR_SWEEP= GENESIS_TEST_SKIP_ITEM_SWEEP= GENESIS_TEST_SKIP_QUEST_WALK=",
            skips[SERIAL_RUN])
        for arguments in (("real-process",), ("spell-sweep",), ("vendor-sweep",), ("item-sweep",), ("quest-walk",), ("real-tables",), ("world-data",), ("client-suite",)):
            with self.subTest(part=arguments):
                other = part_run_of(arguments, True)
                self.assertEqual(other.done.returncode, 0, other.output)
                self.assertEqual(self.shard_given(other), {c: "" for c in self.shard_given(other)})

    def test_the_full_check_gives_no_shard_to_any_run_and_makes_no_folder_of_links(self):
        run = shared_run("full")
        runs = self.shard_given(run)
        self.assertTrue(runs)
        self.assertEqual(set(runs.values()), {""})
        self.assertFalse([c for c in run.commands if "chosen_tests" in c], run.commands)

    def test_a_shard_whose_serial_run_ran_no_test_passes(self):
        def plant(case):
            planted_report_passing(case)
            plant_report(case, "serial", [("skipped", "m02_test", "a_serial_test", 0)])

        run = part_run("shard-serial-ran-nothing", "gleam-test", "2/3", prepare=plant)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.output, r"(?m)^  gleam-test +ok\b")

    def test_a_run_that_counts_no_passed_test_fails_its_shard_by_the_report(self):
        def plant(case):
            plant_report(case, "workers", [("skipped", "m01_test", "a_test", 0), ("skipped", "m02_test", "a_test", 0)])

        run = part_run("shard-first-ran-nothing", "gleam-test", "2/3", prepare=plant)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertEqual(failed_line(self, run.output), "check FAILED: gleam-test")
        self.assertIn("no test ran in shard 2/3", run.output)
        # The count is the report's: the run's own `N passed` line, here 12, does not make it pass.
        self.assertNotIn("no test ran", part_run("shard-first-passes", "gleam-test", "2/3", prepare=planted_report_passing).output)


def nightly_shares() -> list[str]:
    """The shares K/N the nightly's world-data jobs run, from the matrix of that job."""
    found = re.search(r"(?m)^        share: \[(.*)\]$", NIGHTLY.read_text())
    assert found, "the nightly's world-data job names its shares in one flow-style list"
    return re.findall(r'"([^"]*)"', found.group(1))


def planted_world_data_report(*outcomes: str):
    def plant(case: PlantedCheckCase) -> None:
        plant_report(case, "world_data", [(outcome, "m%02d_test" % n, "a_test", 100) for n, outcome in enumerate(outcomes, 1)])

    return plant


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class WorldDataShareTest(unittest.TestCase):
    """`./check part world-data K/N` runs the tests of the tag world_data that shard K of N owns, by
    the rule of the gleam-test shards (test/tools/test_shard.gleam, applied by owned_test.run)."""

    def test_the_world_data_part_runs_every_test_of_its_tag_once_across_its_shares_test(self):
        shares = nightly_shares()
        count = len(shares)
        self.assertGreater(count, 1)
        self.assertEqual(shares, ["%d/%d" % (number, count) for number in range(1, count + 1)], "each share of one split, once")
        for share in shares:
            with self.subTest(share=share):
                run = part_run("world-data-%s" % share.replace("/", "of"), "world-data", share, client=True,
                               prepare=planted_world_data_report("passed"), **WORLD_DATA)
                self.assertEqual(run.done.returncode, 0, run.output)
                tagged = [line for line in run.shard.splitlines() if line.startswith("built test")]
                self.assertEqual(tagged, [tag_run("world_data") + " shard=" + share], "the tag, its share, and no other run")
        ran_nothing = part_run("world-data-share-ran-nothing", "world-data", "2/3", client=True,
                               prepare=planted_world_data_report("skipped", "skipped"), **WORLD_DATA)
        self.assertEqual(failed_line(self, ran_nothing.output), "check FAILED: world-data")
        self.assertIn("no test ran in shard 2/3", ran_nothing.output)
        whole = part_run_of(("world-data",), True)
        self.assertEqual([line for line in whole.shard.splitlines() if line.startswith("built test")],
                         [tag_run("world_data") + " shard="], "a part run with no share runs every test")


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class WorkerCountTest(unittest.TestCase):
    """The worker count is one setting of the check."""

    def test_the_setting_is_given_to_the_test_run_as_the_worker_count(self):
        run = shared_run("workers-3", GENESIS_TEST_WORKERS="3")
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertIn("built test -- --workers 3 --timeout 60000 --json-report REPORT --no-color", run.commands)

    def test_the_worker_setting_reaches_the_fast_tagged_runs(self):
        run = shared_run("fast-workers-3", "fast", GENESIS_TEST_WORKERS="3")
        self.assertEqual(run.done.returncode, 0, run.output)
        tests = [c for c in run.commands if c.startswith("built test")]
        self.assertEqual(
            sorted(tests),
            sorted(c.replace("--workers 2", "--workers 3") for c in FAST_TAG_RUNS))

    def test_an_empty_worker_setting_gives_the_tagged_runs_the_default_count(self):
        # `${GENESIS_TEST_WORKERS:-2}` takes the default for an empty setting as for an unset one.
        run = shared_run("fast-workers-empty", "fast", GENESIS_TEST_WORKERS="")
        self.assertEqual(run.done.returncode, 0, run.output)
        tests = [c for c in run.commands if c.startswith("built test")]
        self.assertEqual(
            sorted(tests),
            sorted(FAST_TAG_RUNS))

    def test_without_the_setting_the_test_run_has_two_workers(self):
        run = shared_run("full")
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertIn(FIRST_RUN, run.commands)
        self.assertFalse([c for c in run.commands if re.match(r"built test -- --workers (?!2 )\d+", c)], run.commands)


class FactFileMergeTest(unittest.TestCase):
    """The fact file merges by union (.gitattributes) while an open branch still appends
    its records at the end, so two such branches' records would otherwise conflict."""

    FACT_FILE = FACT_FILE

    def test_the_fact_file_merges_by_union(self):
        result = subprocess.run(
            ["git", "check-attr", "merge", "--", self.FACT_FILE],
            cwd=REPOSITORY, capture_output=True, text=True, check=True,
        )
        self.assertEqual(result.stdout.strip(), f"{self.FACT_FILE}: merge: union")

    def test_two_branches_appending_records_merge_without_a_conflict(self):
        base = '["a"]\nstatement = "a"\n'
        ours = base + '\n["b"]\nstatement = "b"\n'
        theirs = base + '\n["c"]\nstatement = "c"\n'
        with tempfile.TemporaryDirectory() as folder:
            files = {}
            for name, text in (("base", base), ("ours", ours), ("theirs", theirs)):
                files[name] = Path(folder) / name
                files[name].write_text(text)
            plain = subprocess.run(
                ["git", "merge-file", "-p", str(files["ours"]), str(files["base"]), str(files["theirs"])],
                capture_output=True, text=True,
            )
            self.assertEqual(plain.returncode, 1, "without union the two appends conflict")
            union = subprocess.run(
                ["git", "merge-file", "-p", "--union", str(files["ours"]), str(files["base"]), str(files["theirs"])],
                capture_output=True, text=True, check=True,
            )
        self.assertEqual(set(tomllib.loads(union.stdout)), {"a", "b", "c"})


class ClientTableMergeTest(unittest.TestCase):
    """The committed client-table rows merge by union (.gitattributes): two
    branches that each add rows to the same file would otherwise conflict."""

    FOLDER = REPOSITORY / "test" / "fixture" / "client_tables"

    def test_each_client_table_file_merges_by_union(self):
        files = sorted(self.FOLDER.glob("*.tsv"))
        self.assertTrue(files, "no client-table file found")
        for file in files:
            relative = file.relative_to(REPOSITORY).as_posix()
            result = subprocess.run(
                ["git", "check-attr", "merge", "--", relative],
                cwd=REPOSITORY, capture_output=True, text=True, check=True,
            )
            self.assertEqual(result.stdout.strip(), f"{relative}: merge: union")

    def test_two_branches_appending_a_row_merge_without_a_conflict(self):
        base = "1\tone\n2\ttwo\n"
        ours = base + "3\tthree\n"
        theirs = base + "4\tfour\n"
        with tempfile.TemporaryDirectory() as folder:
            files = {}
            for name, text in (("base", base), ("ours", ours), ("theirs", theirs)):
                files[name] = Path(folder) / name
                files[name].write_text(text)
            plain = subprocess.run(
                ["git", "merge-file", "-p", str(files["ours"]), str(files["base"]), str(files["theirs"])],
                capture_output=True, text=True,
            )
            self.assertEqual(plain.returncode, 1, "without union the two appends conflict")
            union = subprocess.run(
                ["git", "merge-file", "-p", "--union", str(files["ours"]), str(files["base"]), str(files["theirs"])],
                capture_output=True, text=True, check=True,
            )
        self.assertEqual(union.stdout.splitlines(), ["1\tone", "2\ttwo", "3\tthree", "4\tfour"])


SLOW_MODULES = ("test_check_script", "test_merge_when_green", "test_repeat_tests")
PASSING_MODULE = "import unittest\n\n\nclass Planted(unittest.TestCase):\n    def test_passes(self):\n        pass\n"
FAILING_MODULE = "import unittest\n\n\nclass Planted(unittest.TestCase):\n    def test_fails(self):\n        self.fail('PLANTED_QUICK_FAILURE')\n"
# The stub of scripts/workflow/run_tests the planted repository has: it logs its arguments.
RUN_TESTS_STUB = """#!/bin/sh
echo "run_tests $*" >>"$PLANT_LOG"
"""


def plant_module(name: str, text: str):
    def plant(case: PlantedCheckCase) -> None:
        folder = case.repository / "scripts" / "setup"
        (folder / name).write_text(text)
    return plant


def header_text() -> str:
    """The comment block that opens ./check, as one text."""
    header = []
    for line in CHECK.read_text().splitlines():
        if not line.startswith("#"):
            break
        header.append(line)
    return "\n".join(header)


def check_variable(name: str) -> list[str]:
    found = re.findall(r'(?m)^%s="([^"]*)"$' % name, CHECK.read_text())
    assert len(found) == 1, (name, found)
    return found[0].split()


def plant_changes_to(*paths: str, existing: tuple[str, ...] = ()):
    """Plants (on main) the files at `existing`, then changes each of `paths` on the branch."""
    def plant(case: PlantedCheckCase) -> None:
        for path in existing:
            target = case.repository / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text("// planted\n")
        executable(case.repository / "scripts" / "workflow" / "run_tests", RUN_TESTS_STUB)
        for path in paths:
            commit_new_file(case, path)
    return plant


def plant_ci_only(*paths: str, existing: tuple[str, ...] = ()):
    """test_check_script is planted (passing) in the repository, then plant_changes_to the paths."""
    def plant(case: PlantedCheckCase) -> None:
        plant_module("test_check_script.py", PASSING_MODULE)(case)
        plant_changes_to(*paths, existing=existing)(case)
    return plant


def ci_only_rows() -> set[tuple[str, str]]:
    """The rows of ci_only_triggers in ./check, as (pattern, check)."""
    text = CHECK.read_text()
    block = re.search(r"(?ms)^ci_only_triggers=\((.*?)^\)", text)
    assert block, "./check has no ci_only_triggers"
    return {tuple(row.split("|", 1)) for row in re.findall(r'(?m)^\s*"([^"]+)"', block.group(1))}


@unittest.skipUnless(RUNNABLE, "the check needs bash, python3.13 and ./check here")
class QuickCheckTest(unittest.TestCase):
    """`./check fast` runs the checks that have failed in CI after passing here: the tests tagged
    registry, the generated-tables check, a quick set of the Python tests, the fact file's form,
    the whole-data tag. `./check ci-only BASE` runs the checks that stay CI-only, by the paths
    the branch changed."""

    def test_fast_runs_registry_tests_part(self):
        def plant(case):
            (case.repository / "test" / "planted_registry_test.gleam").write_text("// PLANTED_REGISTRY_FAILURE\n")

        run = shared_run("fast-registry-failure", "fast", prepare=plant)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: registry-tests$")
        self.assertIn("built test -- --tag registry --workers 2 --no-color", run.commands)

    def test_registry_part_fails_when_no_registry_test_counted(self):
        run = shared_run("fast-registry-ran-nothing", "fast", PLANT_PASSED_REGISTRY="0")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: registry-tests$")
        self.assertIn("no test tagged registry ran", run.output)

    def test_registry_tests_part_is_refused_alone(self):
        run = shared_run("part-registry-tests", "part", "registry-tests")
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertIn("usage", run.output.lower())
        self.assertFalse([c for c in run.commands if c.startswith("built test")], run.commands)
        self.assertIn("registry-tests", parts_reported(shared_run("fast", "fast").output), "the part exists, in ./check fast")

    def test_fast_runs_generated_tables_or_skips_without_client(self):
        with_client = shared_run("fast-client", "fast", client=True)
        self.assertEqual(with_client.done.returncode, 0, with_client.output)
        self.assertIn("built run -m tools/table_generator check", with_client.commands)
        self.assertRegex(with_client.output, r"(?m)^  generated-tables +ok\b")
        without = shared_run("fast", "fast")
        self.assertEqual(without.done.returncode, 0, without.output)
        self.assertRegex(without.output, r"(?m)^  generated-tables +skipped \(.*GENESIS_NO_CLIENT=1")
        self.assertNotIn("built run -m tools/table_generator check", without.commands)
        failing = shared_run("fast-generator-fails", "fast", client=True, PLANT_GENERATOR_FAILS="1")
        self.assertNotEqual(failing.done.returncode, 0, failing.output)
        self.assertRegex(failed_line(self, failing.output), r"^check FAILED: generated-tables$")

    def test_fast_runs_quick_python_set(self):
        run = shared_run("fast-quick-failure", "fast", prepare=plant_module("test_planted_quick_failure.py", FAILING_MODULE))
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: quick-python$")
        self.assertIn("test_planted_quick_failure", run.output)
        self.assertIn("python3.13 -I -m unittest discover -s scripts/setup -p test_planted_quick_failure.py", run.commands)
        # The slow modules stay in CI's tools job, whatever they hold.
        slow = shared_run("fast-slow-module", "fast", prepare=lambda case: [plant_module(name + ".py", FAILING_MODULE)(case) for name in SLOW_MODULES])
        self.assertEqual(slow.done.returncode, 0, slow.output)
        self.assertFalse([c for c in slow.commands if any(name in c for name in SLOW_MODULES)], slow.commands)

    def test_whole_data_sweep_without_tag_fails_fast(self):
        def plant(case):
            import importlib.util

            spec = importlib.util.spec_from_file_location("whole_data_tag", HERE / "test_whole_data_tag.py")
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            shutil.copyfile(HERE / "test_whole_data_tag.py", case.repository / "scripts" / "setup" / "test_whole_data_tag.py")
            for name, count in module.WHOLE_DATA_TESTS.items():
                path = case.repository / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("".join('pub fn t%d_test() {\n  unitest.tag("world_data")\n  whole_data.sweep(x)\n}\n' % n for n in range(count)))
            (case.repository / "test" / "planted_untagged_test.gleam").write_text("pub fn planted_test() {\n  whole_data.sweep(x)\n}\n")

        run = shared_run("fast-whole-data", "fast", prepare=plant)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: quick-python$")
        self.assertIn("test_whole_data_tag", run.output)
        clean = shared_run("fast-whole-data-tagged", "fast", prepare=lambda case: plant(case) or (case.repository / "test" / "planted_untagged_test.gleam").unlink())
        self.assertEqual(clean.done.returncode, 0, clean.output)

    def ci_only(self, key: str, *paths: str, existing: tuple[str, ...] = (), **settings: str) -> Run:
        return shared_run(key, "ci-only", "main", client=True, prepare=plant_ci_only(*paths, existing=existing), **settings)

    def test_ci_only_selects_checks_by_changed_paths(self):
        script = self.ci_only("ci-only-check", "check")
        self.assertEqual(script.done.returncode, 0, script.output)
        self.assertIn("python3.13 -I -m unittest discover -s scripts/setup -p test_check_script.py", script.commands)
        self.assertRegex(script.output, r"(?m)^ci-only: .*test_check_script.* because check$")
        self.assertFalse([c for c in script.commands if "test_planted_changed" in c or " test -- " in c], script.commands)
        rows = self.ci_only("ci-only-rows", "test/fixture/client_tables/planted.txt", existing=("test/fixture/client_tables/planted.txt",))
        self.assertEqual(rows.done.returncode, 0, rows.output)
        self.assertTrue([c for c in rows.commands if "--tag client_rows" in c], rows.commands)
        tests = self.ci_only("ci-only-tests", "test/planted_changed_test.gleam", existing=("test/planted_changed_test.gleam",))
        self.assertEqual(tests.done.returncode, 0, tests.output)
        self.assertIn("built test -- test/planted_changed_test.gleam --no-color", tests.commands)
        guidance = self.ci_only("ci-only-guidance", "CLAUDE.md", existing=("CLAUDE.md",))
        self.assertEqual(guidance.done.returncode, 0, guidance.output)
        self.assertFalse([c for c in guidance.commands if c.startswith(("built test", "python3.13 -I -m unittest"))], guidance.commands)

    def test_a_changed_spawn_migration_selects_the_spawn_count_tests(self):
        # A change that adds stored creatures moves the counts two whole-data tests pin, which only the nightly
        # ran: #2616 (a migration) and #2330 (the rule of which stored rows start) were seen there, after the merge.
        counts = [
            "data/table/world_data_counts_test.the_whole_world_database_starts_the_decoded_number_of_spawns_in_each_world_test",
            "root/creature_ground_path_real_test.the_creatures_the_ground_rule_leaves_in_the_air_or_under_it_are_counted_test",
        ]
        commands = ["built test -- --test %s --json-report REPORT --no-color" % name for name in counts]
        # The zone tests share one import of the world database, so they are one run of their file.
        commands.append("built test -- test/priv/zone_places_test.gleam --json-report REPORT --no-color")
        migration = "priv/migrations/0999_planted_spawns.sql"

        def change_migration(key, outcome):
            def plant(case):
                plant_ci_only(migration)(case)
                plant_report(case, "workers", [(outcome, "m_test", "a_test", 100)])

            return shared_run(key, "ci-only", "main", client=True, prepare=plant, **WORLD_DATA)

        run = change_migration("ci-only-spawn-migration", "passed")
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertRegex(run.output, r"(?m)^ci-only: spawn-counts because %s$" % re.escape(migration))
        self.assertEqual([c for c in run.commands if c.startswith("built test")], commands, "one run for each count, so neither loads over the other")
        self.assertEqual(run.whole_data.splitlines(), [c + " GENESIS_WHOLE_DATA=1" for c in commands], "the ground count is a whole-data sweep")
        self.assertEqual(run.limits.splitlines(), [c + " limit=450000" for c in commands], "the spawn-counts row's limit: a test loads the world")
        # A test that skipped, or is gone, counted nothing: the part fails.
        skipped = change_migration("ci-only-spawn-skipped", "skipped")
        self.assertNotEqual(skipped.done.returncode, 0, skipped.output)
        self.assertRegex(failed_line(self, skipped.output), r"^check FAILED: spawn-counts$")
        # CI's pull request run asks for the verdict alone: 0 when no changed file can move a count, so the leg stops.
        for path, status in [
            (migration, 1), ("src/genesis_prime/shared/creature/spawn.gleam", 1),
            ("src/genesis_prime/shared/creature/creature_unit_type.gleam", 1),
            ("src/genesis_prime/shared/creature/spawn_ground.gleam", 1), ("CLAUDE.md", 0),
        ]:
            with self.subTest(path):
                verdict = shared_run("spawn-scope-" + path, "spawn-scope", "main", prepare=plant_changes_to(path), GITHUB_ACTIONS="true")
                self.assertEqual(verdict.done.returncode, status, verdict.output)
                self.assertEqual([c for c in verdict.commands if not c.startswith(("git", "psql"))], [], "the verdict starts nothing")

    def test_a_changed_place_file_selects_the_zone_tests(self):
        # The zone tests read the world database, so no other part of a pull request runs them.
        for path in (
            "priv/places/planted.sql", "dev/tools/import_zone.gleam", "dev/tools/import_zone/stand_rule.gleam",
            "test/priv/zone_places_test.gleam",
        ):
            with self.subTest(path):
                verdict = shared_run("spawn-scope-" + path, "spawn-scope", "main", prepare=plant_changes_to(path), GITHUB_ACTIONS="true")
                self.assertEqual(verdict.done.returncode, 1, verdict.output)

    def test_ci_only_with_no_trigger_starts_nothing(self):
        run = self.ci_only("ci-only-guidance", "CLAUDE.md", existing=("CLAUDE.md",))
        self.assertEqual(run.done.returncode, 0, run.output)
        lines = [line for line in run.output.splitlines() if line.strip()]
        self.assertEqual(len(lines), 1, run.output)
        self.assertRegex(lines[0], r"^ci-only: ")
        self.assertEqual([c for c in run.commands if not c.startswith(("git", "psql"))], [], run.commands)

    def test_ci_only_runs_its_checks_as_parts_after_the_one_build(self):
        # A changed client fixture and a changed test file select two checks that both start the built
        # code. gleam-build is the only part that compiles (the header says why), so neither runs `gleam
        # test`, and the summary lists each as a part, with the watchdog and the budget of the check.
        paths = ("test/fixture/client_tables/planted.txt", "test/planted_changed_test.gleam")
        run = self.ci_only("ci-only-both", *paths, existing=paths)
        self.assertEqual(run.done.returncode, 0, run.output)
        compiling = [c for c in run.commands if c.startswith("gleam ")]
        self.assertEqual(compiling, ["gleam build --warnings-as-errors"], run.commands)
        self.assertFalse([c for c in run.commands if c.startswith("run_tests")], run.commands)
        built = [index for index, c in enumerate(run.commands) if c.startswith("built test")]
        self.assertEqual(len(built), 2, run.commands)
        self.assertLess(run.commands.index("gleam build --warnings-as-errors"), min(built), run.commands)
        for part in ("gleam-build", "client-suite", "changed-tests"):
            self.assertRegex(run.output, r"(?m)^  %s +ok\b" % part)
        self.assertRegex(run.output, r"(?m)^check passed \(ci-only\), wall time \d+s, budget \d+s$")

    def test_ci_only_names_the_failed_check_and_prints_its_log(self):
        def plant(case):
            plant_module("test_check_script.py", FAILING_MODULE)(case)
            plant_changes_to("check")(case)

        run = shared_run("ci-only-failing", "ci-only", "main", client=True, prepare=plant)
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: test_check_script$")
        self.assertIn("PLANTED_QUICK_FAILURE", run.output)

    def test_ci_only_runs_each_module_fast_leaves_out(self):
        # A module added to quick_python_slow is left out of ./check fast and runs in ./check ci-only
        # when the script or a file of scripts changed, with no second list to add it to.
        def plant(case):
            text = (case.repository / "check").read_text()
            self.assertIn('quick_python_slow="', text)
            (case.repository / "check").write_text(text.replace('quick_python_slow="', 'quick_python_slow="test_planted_slow ', 1))
            (case.repository / "scripts" / "workflow").mkdir(parents=True, exist_ok=True)
            (case.repository / "scripts" / "workflow" / "test_planted_slow.py").write_text(PASSING_MODULE)
            for name in SLOW_MODULES:
                folder = next(f for f in ("setup", "workflow", "data") if (REPOSITORY / "scripts" / f / (name + ".py")).exists())
                (case.repository / "scripts" / folder).mkdir(parents=True, exist_ok=True)
                (case.repository / "scripts" / folder / (name + ".py")).write_text(PASSING_MODULE)
            plant_changes_to("check")(case)

        run = shared_run("ci-only-every-slow-module", "ci-only", "main", client=True, prepare=plant)
        self.assertEqual(run.done.returncode, 0, run.output)
        for name in ("test_planted_slow", *SLOW_MODULES):
            self.assertTrue([c for c in run.commands if c.endswith("-p %s.py" % name)], (name, run.commands))
        fast = shared_run("fast-with-a-slow-module", "fast", prepare=lambda case: plant(case))
        self.assertEqual(fast.done.returncode, 0, fast.output)
        self.assertFalse([c for c in fast.commands if "test_planted_slow" in c], fast.commands)

    def test_the_old_script_path_module_is_in_the_quick_set(self):
        run = shared_run("fast-old-script-path", "fast", prepare=plant_module("test_no_old_script_path_remains.py", FAILING_MODULE))
        self.assertNotEqual(run.done.returncode, 0, run.output)
        self.assertRegex(failed_line(self, run.output), r"^check FAILED: quick-python$")
        self.assertEqual(check_variable("quick_python_slow"), list(SLOW_MODULES))

    def test_a_python_module_with_no_test_is_no_failure_in_the_quick_set(self):
        # A file named test_*.py that holds no test (a tool: test_list_check.py) ends with status 5.
        run = shared_run("fast-module-with-no-test", "fast", prepare=plant_module("test_planted_tool.py", "import unittest\n"))
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertIn("python3.13 -I -m unittest discover -s scripts/setup -p test_planted_tool.py", run.commands)
        self.assertRegex(run.output, r"(?m)^  quick-python +ok\b")

    def test_each_ci_only_row_names_the_paths_its_module_reads(self):
        rows = ci_only_rows()
        scripts = ".claude/skills/decoding-the-client/scripts"
        reads = {
            "test_check_script": [
                ".github/workflows/check.yml", ".tool-versions", ".gitattributes",
                scripts + "/check_support.py", scripts + "/query_client.py", scripts + "/ghidra_env.py", scripts + "/formulas_by_hand.py",
                "test/tools/test_shard.gleam", "test/tools/test_shard_test.gleam", "test/fixture/client_tables/**",
            ],
            "test_repeat_tests": [".github/workflows/check.yml", "test/genesis_prime_test.gleam"],
            "client-suite": [
                "test/fixture/client_tables/**", "test/fixture/client_topics/**", scripts + "/**", ".claude/skills/playing-live/scripts/**",
                "src/genesis_prime/data/message/schema.toml",
            ],
        }
        for check, paths in reads.items():
            for path in paths:
                self.assertIn((path, check), rows, "%s reads %s" % (check, path))
        self.assertNotIn(("test/fixture/client_topics/**", "test_check_script"), rows, "it reads nothing in a topic's file")

    def test_the_header_names_the_gap_of_the_bot_closure_and_what_ci_only_runs(self):
        text = header_text().replace("\n#", "")
        self.assertIn("import closure", text, "the header names the files test_check_script reads that no row selects")
        self.assertNotIn("no watchdog", text)
        found = re.search(r"\./check ci-only BASE\s+(.*?)\s+A part run starts", text, re.DOTALL)
        self.assertTrue(found, "the header describes ci-only")
        self.assertRegex(found.group(1), r"setup check")
        self.assertRegex(found.group(1), r"watchdog")

    def test_the_tools_row_names_the_two_steps_that_stay_in_ci(self):
        tools = next(line for line in header_text().splitlines() if line.startswith("#   tools:"))
        workflow = (REPOSITORY / ".github" / "workflows" / "check.yml").read_text()
        for script in ("cited_things", "migration_base"):
            self.assertIn(script + ".py", workflow, "a step of the tools job runs it")
            self.assertIn(script, tools)

    def test_the_quick_sets_folders_are_the_tools_jobs_folders(self):
        workflow = (REPOSITORY / ".github" / "workflows" / "check.yml").read_text()
        found = re.search(r"for folder in ([a-z ]+); do\s+python3\.13 -I -m unittest discover -s \"scripts/\$folder\"", workflow)
        self.assertTrue(found, "the tools job runs the Python tests of a list of folders")
        self.assertEqual(check_variable("quick_python_folders"), ["scripts/" + folder for folder in found.group(1).split()])

    def test_ci_only_budget_is_its_slowest_check_times_one_and_a_quarter(self):
        tools = next(line for line in header_text().splitlines() if line.startswith("#   tools:"))
        slowest = int(re.search(r"test_check_script alone takes (\d+) s", tools).group(1))
        self.assertRegex(CHECK.read_text(), r"(?m)^ci_only_budget=\$\{GENESIS_CHECK_CI_ONLY_BUDGET_SECONDS:-%d\}$" % -(-slowest * 5 // 4))

    def test_light_scope_runs_exactly_fast_parts(self):
        run = scoped_run("light-only", plant_light_changes)
        self.assertEqual(run.done.returncode, 0, run.output)
        self.assertEqual(without_branch_current(run.output), QUICK_PARTS, run.output)
        self.assertEqual(check_variable("fast_parts"), QUICK_PARTS)
        self.assertEqual(check_variable("fast_tag_parts"), ["gap-tests", "code-rule-tests", "registry-tests"])
        self.assertEqual(check_variable("fast_other_parts"), ["generated-tables", "quick-python"])
        self.assertFalse([c for c in run.commands if "--tag registry" in c], run.commands)

    def test_fast_budget_row_equals_remeasured_value(self):
        found = re.search(r"re-measured\D+(\d+), (\d+) and (\d+) s.*?budget (\d+) s", header_text().replace("\n#", ""), re.DOTALL)
        self.assertTrue(found, "the header states the runs of ./check fast that set its budget")
        *walls, budget = map(int, found.groups())
        self.assertEqual(budget, -(-max(walls) * 5 // 4), "the slowest of the runs, times 1.25, rounded up")
        self.assertEqual(budget, BudgetTest.FAST_BUDGET)
        self.assertRegex(CHECK.read_text(), r"(?m)^fast_budget=\$\{GENESIS_CHECK_FAST_BUDGET_SECONDS:-%d\}$" % budget)


class HeaderTest(unittest.TestCase):
    """The comment block that opens ./check lists its parts."""

    def test_the_checks_header_puts_each_part_on_its_own_line(self):
        header = []
        for line in CHECK.read_text().splitlines():
            if not line.startswith("#"):
                break
            header.append(line)
        joined = [line for line in header if "#" in line[1:]]
        self.assertEqual(joined, [], "a header line holds two comment lines run together")


if __name__ == "__main__":
    unittest.main()
