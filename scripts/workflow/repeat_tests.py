"""Runs the test files a branch adds or changes many times at once, so a test that depends on timing fails in the pull request that brings it.

    python3.13 -I scripts/workflow/repeat_tests.py [--load] BASE
    python3.13 -I scripts/workflow/repeat_tests.py --list BASE

BASE is the branch the pull request goes into (CI passes origin/<base branch>). The files are
the `test/**/*_test.gleam` files added or changed between `git merge-base BASE HEAD` and HEAD
(a deleted file, a support module and a file the branch leaves alone are not; a renamed file
is a file at its new path). `--list` prints them one per line and runs nothing. With none, a
run prints that and exits 0.

`--load` runs one busy process per core (os.process_cpu_count) beside the test VMs for the length of
the repeat, so a test that fails or hangs only on a busy machine fails here (a machine's own tests ran at a
load average of 9 to 19 on 12 cores when a whole-server test hung that this tool had passed 36 times). The busy processes
are stopped when the repeat ends, however it ends, and end by themselves if this script is killed.
CI's repeat job does not pass it: on its 4-core runner, one busy process per core beside 4 VMs starved the VMs' warm-up
(module loading) for minutes, and runs were killed there (runs 49333564869, 49369865241, 49374468622).

GENESIS_REPEAT_AT_ONCE is a ceiling: the script asks the Postgres server once (`psql`, with ./check's
PGHOST, PGPORT and PGUSER defaults) how many connections it has free, and starts no more VMs at once
than hold CONNECTIONS_PER_VM each, at least 1, because a whole-server test that cannot connect fails with
"too many clients already". When the server cannot be asked, the ceiling starts and one `check WARNING:`
line says why.

GENESIS_REPEAT_RUNS (default 40) is the number of VM starts in all; each file gets
max(2, GENESIS_REPEAT_RUNS // files) of them, so a pull request with many test files gets
fewer runs of each. Each run is a VM of its own on the code `gleam build` already built,
with its own random seed, GENESIS_REPEAT_AT_ONCE VMs at a time (default the number of
CPUs), so every run is under the load of the others. The seed orders the tests and is also
the run's GENESIS_TEST_SEED_SALT (test/support/fixed_seed.gleam), so each run's whole-server tests
roll other dice: without it all runs would roll the same ones, and a test that depends on a
roll could not fail here. A VM takes the file as its one argument
because unitest runs one file per start (its positional filter), each with --timeout 60000, unitest's limit of a test, so a test that hangs under load ends its run as a failure that names the test. The skip variables are the ones ./check's first test
run sets, less real_process's: the tests tagged serial (they share a machine-wide resource, so VMs side by side
would break them), world_data, bot_measure_exile, bot_measure_dominion, real_tables, spell_sweep, vendor_sweep, item_sweep, quest_walk and client_rows are not run.

A run that does not end fails the run: a test that hangs only under load is the
timing fault this tool looks for. GENESIS_REPEAT_SECONDS (default 450) is the budget for
all the runs together: once it has passed, runs not yet started do not start, and one
`check WARNING:` line says how many runs of each file were done of how many were planned
(a budget that ran out fails nothing). The default is the 15-minute job less about 90 seconds
of setup less the 300 seconds a run already going at the budget may still take. A run still
going after GENESIS_REPEAT_RUN_SECONDS (default 300) is killed so the job ends, and is
reported as a failed run; one whose log has not yet the warm-up notice of every phase (test/genesis_prime_test.gleam
prints "warm-up done: PHASE after N ms" as each ends) is reported as a warm-up stall in that phase, not as a test that never ended. A file whose every test is skipped (or that has none, so unitest says "No tests matched file") runs 0 tests;
it is reported as "not repeated", never as passed, and its later runs do not start.

Each failing run is printed as soon as it ends: its file, seed, why it failed (failing
tests, killed by a signal, a non-zero exit, no result line, still going at the run limit), the command that repeats it
(`GENESIS_TEST_SEED_SALT=SEED gleam test -- FILE --seed SEED --timeout 60000`), the text of the warnings the run logged before its
"Failures:" section (a refusal the server logged is among them, and the section hides it) and the part of its output that
says why. The output of every run is kept in the folder the failure names. The script exits 1 when a run's tests failed, a run crashed or a run was killed at the limit, 2 for a setting or a
git answer it cannot use, and 0 otherwise, warnings included. It starts `erl` from PATH, so run it in a shell that loaded the environment,
`. scripts/setup/environment.sh`, which sets
ERL_AFLAGS to `+hmqd off_heap`, the flag every test VM runs with; without that flag the script prints
why and exits 2, before it starts a run.
"""

import concurrent.futures
import contextlib
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile
import time
from collections import Counter
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent

# What one busy process runs: a spin on one core that ends when the process that started it
# (its first argument) is gone, so a script that is killed leaves no busy process on the machine.
# One line, so a process listing shows it whole.
BUSY_SOURCE = "import os,sys;parent=int(sys.argv[1]);all(iter(lambda:os.getppid()==parent,False))"
BUSY_SECONDS = 5

DEFAULT_RUNS = 40
MINIMUM_RUNS_PER_FILE = 2
DEFAULT_RUN_SECONDS = 300
DEFAULT_BUDGET_SECONDS = 450
WARNING = "check WARNING:"
# The variable test/support/fixed_seed.gleam reads: the salt every seed of a whole-server test is derived with.
SALT_VARIABLE = "GENESIS_TEST_SEED_SALT"
# unitest's limit of a test, in milliseconds: the one ./check gives its runs (--timeout), so a test that
# hangs under the load of the others ends its run as a failure naming it, long before the run limit.
TEST_TIMEOUT_MS = 60000
# The message unitest 2.0.0 prints under a test it ended at the limit.
TIMED_OUT = re.compile(r"Test timed out after (\d+)ms")
# The VM flag scripts/setup/environment.sh puts in ERL_AFLAGS for every VM that runs the tests.
VM_FLAG = "+hmqd off_heap"

# The connections one test VM may hold at once. The largest peak measured is 14, a lower bound
# (the ask-flake map), so a few more than that.
CONNECTIONS_PER_VM = 16

# What the script asks the server, once, before it starts a VM: the connections the server allows,
# keeps for its superuser and has in use (this query's own included, so the count errs low by one).
BUDGET_QUERY = (
    "select current_setting('max_connections')::int, current_setting('superuser_reserved_connections')::int, "
    "(select count(*) from pg_stat_activity where backend_type = 'client backend')"
)
PSQL_SECONDS = 20

# The variables ./check's gleam_test sets for its first test run (test/genesis_prime_test.gleam
# reads them), less the literal peak file and the real_process tag's: a changed file's tests that
# start a real process are repeated like its others.
SKIP_VARIABLES = (
    "GENESIS_TEST_SKIP_SERIAL",
    "GENESIS_TEST_SKIP_WORLD_DATA",
    "GENESIS_TEST_SKIP_BOT_MEASURE_EXILE",
    "GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION",
    "GENESIS_TEST_SKIP_CLIENT_ROWS",
    "GENESIS_TEST_SKIP_REAL_TABLES",
    "GENESIS_TEST_SKIP_SPELL_SWEEP",
    "GENESIS_TEST_SKIP_VENDOR_SWEEP",
    "GENESIS_TEST_SKIP_ITEM_SWEEP",
    "GENESIS_TEST_SKIP_QUEST_WALK",
)

# unitest's status line: "6 passed, no failures", "0 passed, no failures, 12 skipped",
# "5 passed, 1 failures".
PASSED_COUNT = re.compile(r"^(\d+) passed, ", re.MULTILINE)
# unitest's line, with exit status 1, for a file with no test function: a support module named *_test.gleam.
NO_TESTS_MATCHED = re.compile(r"^\s*No tests matched file ", re.MULTILINE)
FAILING_TEST = re.compile(r"^\s*\d+\) (\S+) \(", re.MULTILINE)
FAILURES_MARK = "Failures:"
EXCERPT_LINES = 60
# The header of an Erlang logger report; a warning's text follows it, up to the next header.
WARNING_REPORT_MARK = "=WARNING REPORT===="
ANY_REPORT = re.compile(r"^=[A-Z ]+ REPORT====")
TAIL_LINES = 20
# The line test/genesis_prime_test.gleam prints when a warm-up phase ends, and the phases in the order it runs them.
WARM_UP_MARK = "warm-up done: "
WARM_UP_PHASES = ("fixtures", "preload", "reach", "fact_records", "shared", "tables")


@dataclass(frozen=True)
class Run:
    number: int
    file: str
    seed: int


@dataclass(frozen=True)
class Outcome:
    run: Run
    # passed, failed, no_tests (ran 0 tests), not_run (its file was found to run 0 tests),
    # timed_out (killed at the run limit) or not_started (the budget had passed).
    kind: str
    reason: str
    log: Path | None


class Unusable(Exception):
    """A setting or a git answer the script cannot work with."""


def git(*arguments: str) -> str:
    done = subprocess.run(["git", *arguments], cwd=ROOT, capture_output=True, text=True)
    if done.returncode != 0:
        raise Unusable("git %s failed: %s" % (" ".join(arguments), done.stderr.strip()))
    return done.stdout.strip()


def changed_test_files(base: str) -> list[str]:
    """The test files added or changed since the merge base of base and HEAD, sorted."""
    merge_base = git("merge-base", base, "HEAD")
    names = git(
        "-c", "core.quotePath=false", "diff", "--name-only", "--no-renames", "--diff-filter=d", merge_base, "HEAD", "--", "test"
    )
    return sorted(name for name in names.splitlines() if name.endswith("_test.gleam"))


def cores() -> int:
    """The cores this process may use: the default VMs at once, and the busy processes the load option starts."""
    return os.process_cpu_count() or 1


def busy_command() -> list[str]:
    """What starts one busy process; it watches this process."""
    return [sys.executable, "-I", "-c", BUSY_SOURCE, str(os.getpid())]


@contextlib.contextmanager
def under_load(processes: int):
    """Runs `processes` busy processes for the length of the with block and yields them; they are stopped
    as it ends however it ends (a failing run, an exception, an interrupt)."""
    started: list[subprocess.Popen] = []
    try:
        for _ in range(processes):
            started.append(subprocess.Popen(busy_command(), stdin=subprocess.DEVNULL))
        yield started
    finally:
        for process in started:
            process.terminate()
        for process in started:
            try:
                process.wait(timeout=BUSY_SECONDS)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()


def setting(name: str, default: int) -> int:
    text = os.environ.get(name)
    if text is None:
        return default
    if not text.isdecimal() or int(text) < 1:
        raise Unusable("%s is %r, not a whole number of at least 1" % (name, text))
    return int(text)


def built_command(file: str, seed: int) -> list[str]:
    """The VM `./check`'s run_built starts for genesis_prime_test, with the arguments unitest reads."""
    command = ["erl"]
    for ebin in sorted(ROOT.glob("build/dev/erlang/*/ebin")):
        command += ["-pa", str(ebin)]
    command += ["-eval", "genesis_prime@@main:run(genesis_prime_test)", "-noshell", "-extra"]
    return command + [file, "--seed", str(seed), "--timeout", str(TEST_TIMEOUT_MS), "--no-color"]


class BudgetUnread(Exception):
    """The Postgres server could not be asked how many connections it has free."""


def free_connections() -> tuple[int, int, int]:
    """What the server says, read once: `max_connections`, `superuser_reserved_connections` and the client backends in use.

    The connection variables default as ./check's do (a socket in /tmp, port 5433, user postgres)."""
    environment = {"PGHOST": "/tmp", "PGPORT": "5433", "PGUSER": "postgres", **os.environ}
    try:
        done = subprocess.run(
            ["psql", "-X", "-q", "-A", "-t", "-F", "|", "-d", "postgres", "-c", BUDGET_QUERY],
            env=environment, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=PSQL_SECONDS,
        )
    except (OSError, subprocess.TimeoutExpired) as problem:
        raise BudgetUnread("psql did not run: %s" % problem)
    if done.returncode != 0:
        raise BudgetUnread((done.stderr.strip().splitlines() or ["psql exit status %d" % done.returncode])[0])
    try:
        maximum, reserved, in_use = (int(number) for number in done.stdout.strip().split("|"))
    except ValueError:
        raise BudgetUnread("psql printed %r, not three numbers" % done.stdout.strip())
    return maximum, reserved, in_use


def vms_at_once(ceiling: int, free: int, per_vm: int) -> int:
    """How many VMs to start at once: as many as `free` connections hold `per_vm` each, at most `ceiling`, at least 1."""
    return max(1, min(ceiling, free // per_vm))


def describe_status(status: int) -> str:
    if status < 0:
        return "killed by signal %d" % -status
    return "exit status %d" % status


def execute(run: Run, logs: Path, seconds: int, without_tests: set[str], deadline: float) -> Outcome:
    """Starts the run's VM and classifies how it ended; `without_tests` holds the files found to run 0 tests."""
    if run.file in without_tests:
        return Outcome(run, "not_run", "", None)
    if time.monotonic() >= deadline:
        return Outcome(run, "not_started", "", None)
    log = logs / ("run-%d.log" % run.number)
    environment = {**os.environ, **{variable: "1" for variable in SKIP_VARIABLES}, SALT_VARIABLE: str(run.seed)}
    with open(log, "w") as output:
        try:
            done = subprocess.run(
                built_command(run.file, run.seed), cwd=ROOT, env=environment, stdin=subprocess.DEVNULL,
                stdout=output, stderr=subprocess.STDOUT, timeout=seconds,
            )
        except subprocess.TimeoutExpired:
            return Outcome(run, "timed_out", "still going after %d seconds and was killed" % seconds, log)
    if done.returncode != 0:
        if NO_TESTS_MATCHED.search(log.read_text(errors="replace")):
            without_tests.add(run.file)
            return Outcome(run, "no_tests", "", log)
        timed_out = TIMED_OUT.search(log.read_text(errors="replace"))
        if timed_out is not None:
            return Outcome(run, "failed", "a test timed out after %sms" % timed_out.group(1), log)
        return Outcome(run, "failed", describe_status(done.returncode), log)
    counted = PASSED_COUNT.search(log.read_text(errors="replace"))
    if counted is None:
        return Outcome(run, "failed", "exit status 0 but no unitest result line", log)
    if int(counted.group(1)) == 0:
        without_tests.add(run.file)
        return Outcome(run, "no_tests", "", log)
    return Outcome(run, "passed", "", log)


def repeat_command(run: Run) -> str:
    """The command that repeats the run: the same test order and the same dice."""
    return ". scripts/setup/environment.sh && %s=%d gleam test -- %s --seed %d --timeout %d" % (
        SALT_VARIABLE, run.seed, run.file, run.seed, TEST_TIMEOUT_MS,
    )


def report_failure(outcome: Outcome) -> None:
    assert outcome.log is not None
    text = outcome.log.read_text(errors="replace")
    run = outcome.run
    print()
    print("FAILED %s with seed %d (%s)" % (run.file, run.seed, outcome.reason))
    names = FAILING_TEST.findall(text[text.find(FAILURES_MARK):] if FAILURES_MARK in text else "")
    print("  failing tests: %s" % (", ".join(names) if names else "none named, see the output"))
    print("  repeat it: %s" % repeat_command(run))
    print("  output: %s" % outcome.log)
    lines = text.splitlines()
    start = lines.index(FAILURES_MARK) if FAILURES_MARK in lines else max(len(lines) - TAIL_LINES, 0)
    warnings = warning_lines(lines[:start])
    if warnings:
        print("  warnings the server logged before the failures (the last %d lines):" % EXCERPT_LINES)
        print_excerpt(warnings[-EXCERPT_LINES:])
    print_excerpt(lines[start:start + EXCERPT_LINES])


def warning_lines(lines: list[str]) -> list[str]:
    """The text of each warning report among the lines, which the failures section comes after and so hides.

    A report ends at its blank line, so the lines after it (the test runner's progress and counts) are not warnings."""
    kept: list[str] = []
    inside = False
    for line in lines:
        if ANY_REPORT.match(line):
            inside = line.startswith(WARNING_REPORT_MARK)
        elif not line.strip():
            inside = False
        elif inside:
            kept.append(line)
    return kept


def print_excerpt(lines: list[str]) -> None:
    for line in lines:
        print("    " + line)
    sys.stdout.flush()


def stalled_phase(log_text: str) -> str | None:
    """The warm-up phase a killed run was in (the first the log has no notice for), or None when its warm-up had ended."""
    ended = set(re.findall(r"^%s(\w+) " % re.escape(WARM_UP_MARK), log_text, re.MULTILINE))
    return next((phase for phase in WARM_UP_PHASES if phase not in ended), None)


def report_timeout(outcome: Outcome) -> None:
    run = outcome.run
    print()
    print("FAILED %s with seed %d (%s)" % (run.file, run.seed, outcome.reason))
    assert outcome.log is not None
    text = outcome.log.read_text(errors="replace")
    stalled = stalled_phase(text)
    if stalled is None:
        print("  failing tests: none, the run never ended")
    else:
        print("  warm-up stalled in %s: the run was killed before its tests started, so no test hung" % stalled)
    print("  repeat it: %s" % repeat_command(run))
    print("  output: %s" % outcome.log)
    # A seed and its salt repeat the order and the dice but not the timing of a hang,
    # so the log is the best record of what hung: owned_test's warnings name the waits
    # still open, and output after them can push them out of the tail.
    lines = text.splitlines()
    warnings = [line for line in lines[:-TAIL_LINES] if line.startswith(WARNING)]
    print_excerpt(warnings[-EXCERPT_LINES:] + lines[-TAIL_LINES:])


def schedule(files: list[str], runs_per_file: int) -> list[Run]:
    """The runs, one round over the files after another, each with its own seed."""
    total = runs_per_file * len(files)
    seeds = random.SystemRandom().sample(range(100_000_000, 1_000_000_000), total)
    return [
        Run(round_index * len(files) + position + 1, file, seeds[round_index * len(files) + position])
        for round_index in range(runs_per_file)
        for position, file in enumerate(files)
    ]


def main(arguments: list[str]) -> int:
    options = [argument for argument in arguments if argument.startswith("--")]
    names = [argument for argument in arguments if not argument.startswith("--")]
    list_only = "--list" in options
    load = "--load" in options
    if len(names) != 1 or set(options) - {"--list", "--load"}:
        print("usage: python3.13 -I scripts/workflow/repeat_tests.py [--list] [--load] BASE")
        return 2
    base = names[0]
    try:
        files = changed_test_files(base)
        total = setting("GENESIS_REPEAT_RUNS", DEFAULT_RUNS)
        at_once = setting("GENESIS_REPEAT_AT_ONCE", cores())
        seconds = setting("GENESIS_REPEAT_RUN_SECONDS", DEFAULT_RUN_SECONDS)
        budget = setting("GENESIS_REPEAT_SECONDS", DEFAULT_BUDGET_SECONDS)
    except Unusable as problem:
        print(problem)
        return 2
    if list_only:
        for file in files:
            print(file)
        return 0
    if not files:
        print("no added or changed test file since the merge base with %s, so nothing to repeat" % base)
        return 0
    if VM_FLAG not in os.environ.get("ERL_AFLAGS", ""):
        print(
            "ERL_AFLAGS lacks %r, which every test VM runs with; load the environment first: . scripts/setup/environment.sh"
            % VM_FLAG
        )
        return 2
    if shutil.which("erl") is None:
        print("erl is not on PATH; install the OTP of .tool-versions")
        return 2
    runs_per_file = max(MINIMUM_RUNS_PER_FILE, total // len(files))
    runs = schedule(files, runs_per_file)
    ceiling = at_once
    limit = ""
    try:
        maximum, reserved, in_use = free_connections()
        free = maximum - reserved - in_use
        at_once = vms_at_once(ceiling, free, CONNECTIONS_PER_VM)
        if at_once < ceiling:
            limit = " (limited from %d: the Postgres server has %d connections free of %d, %d for each VM)" % (
                ceiling, free, maximum, CONNECTIONS_PER_VM,
            )
    except BudgetUnread as problem:
        print(
            "%s the Postgres connection budget was not read, so %d VMs start at once whatever the server has free: %s"
            % (WARNING, ceiling, problem),
            flush=True,
        )
    print(
        "repeating %d test file(s) %d times each, %d VMs at once%s, %d seconds at most per run and %d in all: %s"
        % (len(files), runs_per_file, at_once, limit, seconds, budget, ", ".join(files)),
        flush=True,
    )
    logs = Path(tempfile.mkdtemp(prefix="genesis-repeat-tests-"))
    without_tests: set[str] = set()
    passed = failed = 0
    done: Counter[str] = Counter()
    unstarted = False
    deadline = time.monotonic() + budget
    with under_load(cores() if load else 0):
        with concurrent.futures.ThreadPoolExecutor(max_workers=at_once) as pool:
            pending = [pool.submit(execute, run, logs, seconds, without_tests, deadline) for run in runs]
            for future in concurrent.futures.as_completed(pending):
                outcome = future.result()
                if outcome.kind == "not_started":
                    unstarted = True
                elif outcome.kind != "not_run":
                    done[outcome.run.file] += 1
                if outcome.kind == "failed":
                    failed += 1
                    report_failure(outcome)
                elif outcome.kind == "timed_out":
                    failed += 1
                    report_timeout(outcome)
                elif outcome.kind == "passed":
                    passed += 1
    print()
    if unstarted:
        print(
            "%s the %d second budget passed, so runs were not started; done of planned: %s"
            % (WARNING, budget, ", ".join("%s %d of %d" % (file, done[file], runs_per_file) for file in files))
        )
    for file in sorted(without_tests):
        print("not repeated: %s (every test in it is skipped or it has none)" % file)
    if failed:
        print("%d of %d runs failed; the output of every run is in %s" % (failed, passed + failed, logs))
        return 1
    shutil.rmtree(logs)
    if passed == 0:
        print("no run ran a test, so nothing was repeated")
        return 0
    print("all %d runs passed" % passed)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
