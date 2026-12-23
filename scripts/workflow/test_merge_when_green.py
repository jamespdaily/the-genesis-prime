"""scripts/workflow/merge_when_green.sh: each path of the merge of one pull request, on a planted `git`, `gh`
and `pr_wait.sh`, and the safety properties again on a real git with a local bare origin.

The script is copied into a temporary `scripts/workflow/` beside a planted pr_wait.sh, and runs with a PATH
whose `git` and `gh` are planted. Every call is kept in PLANT_DIR/calls as one line. The merge
worktree (MERGE_WHEN_GREEN_WORKTREE) is a folder of the test's own.

- git: `worktree add --detach DIR REF` makes DIR with a planted `check` in it; `worktree remove`
  removes it; `rev-parse HEAD` prints PLANT_DIR/head (the pull request's head, a new one after
  each merge of main); `rev-parse --git-common-dir` prints one fixed folder; `merge-base
  --is-ancestor origin/main HEAD` answers yes or no from the next line of PLANT_DIR/ancestry (the
  last again when they run out), so a test states how main moves as a list; `merge --no-edit
  origin/main` conflicts in PLANT_CONFLICT_FILES when that is set, else makes the next head;
  `diff --name-only --diff-filter=U` prints the conflicted files.
- gh: `pr view` answers with the pull request (OPEN, main, the branch, the head); `pr view --json closingIssuesReferences` prints the issue numbers
  in PLANT_CLOSES; `pr merge` is only kept.
- card.sh: only kept (`card status N Done`); it fails with PLANT_CARD_FAILS, printing its error.
- pr_wait.sh: ends with PLANT_WAIT_STATUS (default 0), after printing PLANT_WAIT_STDERR.
- check (in the worktree): ends with PLANT_CHECK_STATUS (default 0).

The real-git tests plant only `gh` (answering from the local origin), pr_wait.sh and a small
`check` committed on the branch; git is the machine's.

The tests merge nothing: gh never reaches GitHub.

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_merge_when_green.py'
"""

import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE.parent / "setup") not in sys.path:
    sys.path.insert(0, str(HERE.parent / "setup"))

from plant_support import NEXT_LINE  # noqa: E402

SCRIPT = HERE / "merge_when_green.sh"
LOCK_HELPER = HERE / "merge_lock.py"

RUNNABLE = shutil.which("bash") is not None and shutil.which("git") is not None

BRANCH = "jimd/1-the-step"
FIRST_HEAD = "head0"

GIT_STUB = """#!/bin/bash
echo "git $*" >> "$PLANT_DIR/calls"
if [ "$1" = -C ]; then shift 2; fi
command=$1
shift
""" + NEXT_LINE + """case "$command" in
  fetch|clean) ;;
  reset)
    if [ -d "$PLANT_DIR/prs" ]; then
      branch=${!#}; branch=${branch#origin/}
      awk -v b="$branch" '$1 == b { print $2 }' "$PLANT_DIR"/prs/* > "$PLANT_DIR/head"
    fi ;;
  worktree)
    case "$1" in
      prune) ;;
      add)
        mkdir -p "$3"
        touch "$3/.git"
        printf '#!/bin/bash\\necho "check $*" >> "$PLANT_DIR/calls"\\nexit "${PLANT_CHECK_STATUS:-0}"\\n' > "$3/check"
        chmod +x "$3/check" ;;
      remove) rm -rf "${@: -1}" ;;
    esac ;;
  rev-parse)
    case "$*" in
      *--git-common-dir*) echo /planted/git-common-dir ;;
      *) cat "$PLANT_DIR/head" ;;
    esac ;;
  merge-base) [ "$(next_line ancestry ancestry_asked)" = yes ] ;;
  rev-list) echo 1 ;;
  merge)
    [ "$1" = --abort ] && exit 0
    if [ -n "$PLANT_CONFLICT_FILES" ]; then echo "CONFLICT (content)"; exit 1; fi
    n=$(cat "$PLANT_DIR/merges" 2>/dev/null || echo 0)
    n=$((n + 1)); echo "$n" > "$PLANT_DIR/merges"
    echo "head$n" > "$PLANT_DIR/head" ;;
  diff) printf '%s\\n' $PLANT_CONFLICT_FILES ;;
  push) ;;
  *) echo "planted git: unexpected $command $*" >&2; exit 9 ;;
esac
"""

CHECK_STUB = """#!/bin/bash
echo "check $*" >> "$PLANT_DIR/calls"
exit "${PLANT_CHECK_STATUS:-0}"
"""

GH_STUB = """#!/bin/bash
echo "gh $*" >> "$PLANT_DIR/calls"
number=$3
planted="$PLANT_DIR/prs/$number"
[ -n "$PLANT_HANG" ] && exec sleep 30
case "$1 $2" in
  "pr view")
    case "$*" in
      *closingIssuesReferences*) for issue in $PLANT_CLOSES; do echo "$issue"; done ;;
      *baseRefName*)
        if [ -f "$planted" ]; then
          read -r branch head draft state < "$planted"
          echo "${state:-OPEN} main $branch $head $draft"
        else
          echo "OPEN main $PLANT_BRANCH $(cat "$PLANT_DIR/head")"
        fi ;;
      *) cat "$PLANT_DIR/head" ;;
    esac ;;
  "pr ready") read -r branch head draft < "$planted"; echo "$branch $head false" > "$planted" ;;
  "pr merge") ;;
  *) echo "planted gh: unexpected $*" >&2; exit 9 ;;
esac
"""

CARD_STUB = """#!/bin/bash
echo "card $*" >> "$PLANT_DIR/calls"
if [ -n "$PLANT_CARD_FAILS" ]; then echo "card: the board refused #$2" >&2; exit 1; fi
"""

PR_WAIT_STUB = """#!/bin/bash
echo "pr_wait $*" >> "$PLANT_DIR/calls"
[ -n "$PLANT_WAIT_STDERR" ] && echo "$PLANT_WAIT_STDERR" >&2
exit "${PLANT_WAIT_STATUS:-0}"
"""


def executable(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    path.chmod(path.stat().st_mode | stat.S_IXUSR)


def steps(calls: list[str]) -> list[str]:
    """The calls that matter to the order of a merge, each as one word."""
    named = [
        (r"^git .*reset .*--hard .*origin/" + re.escape(BRANCH) + "$", "reset"),
        (r"^git .*merge --no-edit .*origin/main", "merge-main"),
        (r"^git .*merge --abort", "abort"),
        (r"^check fast$", "check"),
        (r"^git .*push ", "push"),
        (r"^pr_wait 7$", "wait"),
        (r"^gh pr merge 7 ", "merge"),
    ]
    return [word for call in calls for pattern, word in named if re.search(pattern, call)]


@unittest.skipUnless(RUNNABLE, "merge_when_green.sh needs bash and git")
class MergeWhenGreenTest(unittest.TestCase):
    def merge(
        self, ancestry: list[str], *, existing: bool = False, **plant: str,
    ) -> subprocess.CompletedProcess:
        directory = tempfile.TemporaryDirectory(prefix="genesis-merge-when-green-")
        self.addCleanup(directory.cleanup)
        root = Path(directory.name).resolve()
        state, caller, worktree = root / "state", root / "caller", root / "merge-worktree"
        state.mkdir()
        caller.mkdir()
        (state / "ancestry").write_text("\n".join(ancestry) + "\n")
        (state / "head").write_text(FIRST_HEAD + "\n")
        if existing:
            worktree.mkdir()
            (worktree / ".git").touch()
            executable(worktree / "check", CHECK_STUB)
        executable(root / "bin" / "git", GIT_STUB)
        executable(root / "bin" / "gh", GH_STUB)
        executable(root / "repository" / "scripts" / "workflow" / "pr_wait.sh", PR_WAIT_STUB)
        executable(root / "repository" / "scripts" / "workflow" / "card.sh", CARD_STUB)
        shutil.copyfile(SCRIPT, root / "repository" / "scripts" / "workflow" / "merge_when_green.sh")
        shutil.copyfile(LOCK_HELPER, root / "repository" / "scripts" / "workflow" / "merge_lock.py")
        environment = {
            "PATH": f"{root / 'bin'}:{os.environ['PATH']}", "PLANT_DIR": str(state), "PLANT_BRANCH": BRANCH,
            "MERGE_WHEN_GREEN_POLL_SECONDS": "0", "MERGE_WHEN_GREEN_WORKTREE": str(worktree),
            "TMPDIR": str(root), **plant,
        }
        done = subprocess.run(
            ["bash", str(root / "repository" / "scripts" / "workflow" / "merge_when_green.sh"), "7"],
            capture_output=True, text=True, env=environment, cwd=caller,
        )
        calls = state / "calls"
        done.calls = calls.read_text().splitlines() if calls.exists() else []
        done.root, done.caller, done.worktree, done.existing = root, caller, worktree, existing
        return done

    def assert_worktree_kept_and_reset(self, done: subprocess.CompletedProcess) -> None:
        """The script worked in the merge worktree, made on first use and reused after, reset to
        the branch before anything else, and left it and its build in place."""
        added = [c for c in done.calls if re.search(r"worktree add --detach \S+ origin/" + BRANCH, c)]
        self.assertEqual(len(added), 0 if done.existing else 1, done.calls)
        self.assertTrue(all(c.split()[-2] == str(done.worktree) for c in added), added)
        self.assertEqual(steps(done.calls)[0], "reset", done.calls)
        self.assertFalse(any("worktree remove" in c for c in done.calls), done.calls)
        self.assertTrue(done.worktree.exists())
        self.assertEqual(list(done.caller.iterdir()), [], "the caller's folder was touched")
        self.assertEqual(sorted(p.name for p in done.root.iterdir() if p.name.startswith("merge-when-green")), [])

    def test_a_branch_that_holds_main_and_has_green_ci_merges_without_a_merge_of_main(self):
        done = self.merge(["yes"])
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(steps(done.calls), ["reset", "wait", "merge"])
        self.assertIn(f"gh pr merge 7 --merge --match-head-commit {FIRST_HEAD}", done.calls)
        self.assert_worktree_kept_and_reset(done)

    def test_main_having_moved_it_is_merged_in_checked_pushed_and_waited_on_before_the_merge(self):
        done = self.merge(["no", "yes"], existing=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(steps(done.calls), ["reset", "merge-main", "check", "push", "wait", "merge"])
        self.assertIn("gh pr merge 7 --merge --match-head-commit head1", done.calls)
        self.assertTrue(any(re.search(rf"push .*origin HEAD:refs/heads/{BRANCH}$", c) for c in done.calls), done.calls)
        self.assert_worktree_kept_and_reset(done)

    def test_main_moving_again_while_ci_runs_repeats_the_merge_of_main_and_the_wait(self):
        done = self.merge(["no", "no", "yes"])
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(
            steps(done.calls),
            ["reset", "merge-main", "check", "push", "wait", "merge-main", "check", "push", "wait", "merge"],
        )
        self.assertIn("gh pr merge 7 --merge --match-head-commit head2", done.calls)
        self.assert_worktree_kept_and_reset(done)

    def test_a_main_that_keeps_moving_stops_after_three_rounds_without_a_merge(self):
        done = self.merge(["no"])
        self.assertEqual(done.returncode, 1)
        self.assertIn("3 rounds", done.stderr)
        self.assertEqual(steps(done.calls), ["reset"] + ["merge-main", "check", "push", "wait"] * 3)
        self.assert_worktree_kept_and_reset(done)

    def test_a_conflict_with_main_stops_names_the_files_and_pushes_nothing(self):
        done = self.merge(["no"], PLANT_CONFLICT_FILES="src/spell.gleam src/cast.gleam")
        self.assertEqual(done.returncode, 1)
        self.assertIn("src/spell.gleam", done.stderr)
        self.assertIn("src/cast.gleam", done.stderr)
        self.assertEqual(steps(done.calls), ["reset", "merge-main", "abort"])
        self.assert_worktree_kept_and_reset(done)

    def test_a_check_fast_that_fails_after_the_merge_pushes_nothing(self):
        done = self.merge(["no"], PLANT_CHECK_STATUS="1")
        self.assertEqual(done.returncode, 1)
        self.assertIn("./check fast failed", done.stderr)
        self.assertEqual(steps(done.calls), ["reset", "merge-main", "check"])
        self.assert_worktree_kept_and_reset(done)

    def test_failing_ci_stops_without_a_merge_and_names_the_failing_job(self):
        done = self.merge(
            ["yes"], PLANT_WAIT_STATUS="1", PLANT_WAIT_STDERR="pr_wait: failing jobs: unit-tests, client-parts",
        )
        self.assertEqual(done.returncode, 1)
        self.assertIn("unit-tests, client-parts", done.stderr)
        self.assertEqual(steps(done.calls), ["reset", "wait"])
        self.assert_worktree_kept_and_reset(done)

    def test_a_wait_that_ends_in_a_github_error_stops_and_is_not_reported_as_failing_ci(self):
        done = self.merge(["yes"], PLANT_WAIT_STATUS="3", PLANT_WAIT_STDERR="pr_wait: a GitHub call failed")
        self.assertEqual(done.returncode, 1)
        self.assertNotIn("CI failed", done.stderr)
        self.assertIn("exit 3", done.stderr)
        self.assertEqual(steps(done.calls), ["reset", "wait"])
        self.assert_worktree_kept_and_reset(done)

    def test_a_pr_wait_deadline_stops_the_merge_naming_exit_4_and_never_merges(self):
        done = self.merge(
            ["yes"], PLANT_WAIT_STATUS="4", PLANT_WAIT_STDERR="pr_wait: deadline of 1500 s passed on pull request 7; still pending: build",
        )
        self.assertEqual(done.returncode, 1)
        self.assertNotIn("CI failed", done.stderr)
        self.assertIn("exit 4", done.stderr)
        self.assertEqual(steps(done.calls), ["reset", "wait"])
        self.assertFalse(any(c.startswith("gh pr merge") for c in done.calls), done.calls)
        self.assert_worktree_kept_and_reset(done)

    def test_a_merge_sets_the_card_of_each_issue_it_closes_to_done(self):
        for closes, cards in [("5", ["card status 5 Done"]), ("5 6", ["card status 5 Done", "card status 6 Done"]), ("", [])]:
            with self.subTest(closes=closes):
                done = self.merge(["yes"], PLANT_CLOSES=closes)
                self.assertEqual(done.returncode, 0, done.stderr)
                self.assertEqual([c for c in done.calls if c.startswith("card ")], cards)
                merged = next(i for i, c in enumerate(done.calls) if c.startswith("gh pr merge 7 "))
                self.assertTrue(all(done.calls.index(card) > merged for card in cards), done.calls)

    def test_a_card_that_cannot_be_moved_is_reported_and_the_merge_stands(self):
        done = self.merge(["yes"], PLANT_CLOSES="5", PLANT_CARD_FAILS="1")
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("#5", done.stderr)
        self.assertIn("the board refused #5", done.stderr)
        self.assertEqual(steps(done.calls), ["reset", "wait", "merge"])
        self.assertEqual([c for c in done.calls if c.startswith("card ")], ["card status 5 Done"], "retried")
        self.assertFalse(any(c.startswith("gh pr close") or "revert" in c for c in done.calls), done.calls)


HOLDER = """
import fcntl, os, sys, time
descriptor = os.open(sys.argv[1], os.O_RDWR | os.O_CREAT)
fcntl.flock(descriptor, fcntl.LOCK_EX)
os.write(descriptor, f"{os.getpid()}\\n".encode())
print("held", flush=True)
time.sleep(120)
"""

SLEEP_STUB = """#!/bin/bash
if [ "$1" = 137 ]; then
  touch "$PLANT_DIR/timer_ran"
  if [ -p /dev/stdout ] || [ -p /dev/stderr ] || [ -p /dev/fd/3 ]; then touch "$PLANT_DIR/timer_holds_pipe"; fi
fi
exec /bin/sleep "$@"
"""

QUEUE_WAIT_STUB = """#!/bin/bash
echo "pr_wait $*" >> "$PLANT_DIR/calls"
number=$1
mkdir "$PLANT_DIR/waiting" 2>/dev/null || echo "overlap at $number" >> "$PLANT_DIR/overlaps"
while [ "$PLANT_HOLD_PR" = "$number" ] && [ -e "$PLANT_DIR/hold" ]; do sleep 0.05; done
sleep 0.1
rmdir "$PLANT_DIR/waiting" 2>/dev/null
status_name=PLANT_WAIT_STATUS_$number
stderr_name=PLANT_WAIT_STDERR_$number
[ -n "${!stderr_name}" ] && echo "${!stderr_name}" >&2
exit "${!status_name:-0}"
"""

# gh for the test of the wait for checks that have not started: `pr checks` answers from
# PLANT_DIR/checks, one JSON list per line; pr_wait.sh is the real one.
CHECKS_GH_STUB = GH_STUB.replace(
    '      *) cat "$PLANT_DIR/head" ;;',
    '      *mergeable*) echo \'{"mergeable":"MERGEABLE"}\' ;;\n      *) cat "$PLANT_DIR/head" ;;',
).replace(
    '  "pr ready")',
    '''  "pr checks") next_line checks checks_asked ;;
  "pr ready")''',
).replace('number=$3', NEXT_LINE + 'number=$3', 1)


@unittest.skipUnless(RUNNABLE, "merge_when_green.sh needs bash and git")
class MergeWhenGreenQueueTest(unittest.TestCase):
    """A list of pull requests, each planted with its branch and head in PLANT_DIR/prs/N."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="genesis-merge-when-green-queue-")
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.state, self.caller = self.root / "state", self.root / "caller"
        (self.state / "prs").mkdir(parents=True)
        self.caller.mkdir()
        (self.state / "ancestry").write_text("yes\n")
        (self.state / "head").write_text(FIRST_HEAD + "\n")
        executable(self.root / "bin" / "git", GIT_STUB)
        executable(self.root / "bin" / "gh", GH_STUB)
        self.workflow = self.root / "repository" / "scripts" / "workflow"
        executable(self.workflow / "pr_wait.sh", QUEUE_WAIT_STUB)
        shutil.copyfile(SCRIPT, self.workflow / "merge_when_green.sh")
        shutil.copyfile(LOCK_HELPER, self.workflow / "merge_lock.py")
        self.environment = {
            "PATH": f"{self.root / 'bin'}:{os.environ['PATH']}", "PLANT_DIR": str(self.state),
            "MERGE_WHEN_GREEN_POLL_SECONDS": "0",
            "MERGE_WHEN_GREEN_WORKTREE": str(self.root / "merge-worktree"), "TMPDIR": str(self.root),
        }

    def plant(self, *numbers: int, draft: tuple[int, ...] = (), closed: tuple[int, ...] = ()) -> None:
        for number in numbers:
            (self.state / "prs" / str(number)).write_text(
                f"jimd/{number}-step head-of-{number} {'true' if number in draft else 'false'}"
                f" {'CLOSED' if number in closed else 'OPEN'}\n"
            )

    def hold_lock(self) -> subprocess.Popen:
        """A live process holding the lock, as a run inside the worktree does."""
        holder = subprocess.Popen(
            [sys.executable, "-I", "-c", HOLDER, str(self.root / "merge-worktree.lock")],
            stdout=subprocess.PIPE, text=True,
        )
        self.addCleanup(holder.wait)
        self.addCleanup(holder.kill)
        self.assertEqual(holder.stdout.readline().strip(), "held")
        return holder

    def start(self, *numbers: int, **plant: str) -> subprocess.Popen:
        return subprocess.Popen(
            ["bash", str(self.workflow / "merge_when_green.sh"), *map(str, numbers)],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, cwd=self.caller,
            env={**self.environment, **plant},
        )

    def run_list(self, *numbers: int, **plant: str) -> subprocess.CompletedProcess:
        process = self.start(*numbers, **plant)
        out, err = process.communicate(timeout=60)
        return subprocess.CompletedProcess(process.args, process.returncode, out, err)

    def calls(self) -> list[str]:
        path = self.state / "calls"
        return path.read_text().splitlines() if path.exists() else []

    def words(self) -> list[str]:
        """The calls that matter, each as `wait N`, `merge N` or `ready N`."""
        found = []
        for call in self.calls():
            match = re.match(r"^pr_wait (\d+)$|^gh pr (merge|ready) (\d+)", call)
            if match:
                found.append(f"wait {match.group(1)}" if match.group(1) else f"{match.group(2)} {match.group(3)}")
        return found

    def test_a_list_of_pull_requests_merges_in_the_order_given_one_at_a_time(self):
        self.plant(1, 2, 3)
        done = self.run_list(3, 1, 2)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.words(), ["wait 3", "merge 3", "wait 1", "merge 1", "wait 2", "merge 2"])
        self.assertFalse((self.state / "overlaps").exists(), "two CI waits ran at once")

    def test_the_list_stops_at_the_first_failure_and_names_it_leaving_the_rest(self):
        self.plant(1, 2, 3)
        done = self.run_list(
            1, 2, 3, PLANT_WAIT_STATUS_2="1", PLANT_WAIT_STDERR_2="pr_wait: failing jobs: unit-tests",
        )
        self.assertEqual(done.returncode, 1)
        self.assertEqual(self.words(), ["wait 1", "merge 1", "wait 2"])
        self.assertRegex(done.stderr, r"pull request 2\b.*unit-tests")
        self.assertFalse(any(re.search(r"pr_wait 3|jimd/3-step|pr (merge|ready) 3", call) for call in self.calls()), self.calls())

    def test_a_draft_pull_request_is_marked_ready_before_it_is_merged(self):
        self.plant(1, 2, draft=(2,))
        done = self.run_list(1, 2)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.words(), ["wait 1", "merge 1", "ready 2", "wait 2", "merge 2"])

    def test_checks_that_have_not_started_are_waited_for_not_judged(self):
        self.plant(1)
        executable(self.root / "bin" / "gh", CHECKS_GH_STUB)
        shutil.copyfile(SCRIPT.parent / "pr_wait.sh", self.workflow / "pr_wait.sh")
        shutil.copyfile(SCRIPT.parent / "pr_wait.py", self.workflow / "pr_wait.py")
        (self.state / "checks").write_text(
            "[]\n[]\n"
            '[{"name":"check","bucket":"pending"}]\n'
            '[{"name":"unit-tests","bucket":"pass"},{"name":"check","bucket":"pass"}]\n'
        )
        done = self.run_list(1, PR_WAIT_POLL_SECONDS="0.05", PR_WAIT_NO_CHECK_SECONDS="30")
        self.assertEqual(done.returncode, 0, done.stderr)
        calls = self.calls()
        asked = [c for c in calls if c.startswith("gh pr checks 1")]
        self.assertEqual(len(asked), 4, calls)
        merge = "gh pr merge 1 --merge --match-head-commit head-of-1"
        self.assertLess(len(calls) - 1 - calls[::-1].index(asked[-1]), calls.index(merge))

    def test_a_second_run_waits_for_the_lock_and_then_runs(self):
        self.plant(1, 2)
        (self.state / "hold").touch()
        first = self.start(1, PLANT_HOLD_PR="1")
        for _ in range(100):
            if "pr_wait 1" in self.calls():
                break
            time.sleep(0.1)
        self.assertIn("pr_wait 1", self.calls(), "the first run never reached its wait")
        second = self.start(2, MERGE_WHEN_GREEN_POLL_SECONDS="0.05")
        self.assertIn("waiting for another run", second.stderr.readline(), "the second run never reached its wait")
        self.assertIsNone(second.poll(), "the second run ended while the first held the worktree")
        self.assertFalse(any(re.search(r"pr_wait 2|jimd/2-step|pr (merge|ready) 2", call) for call in self.calls()), self.calls())
        (self.state / "hold").unlink()
        first_out, first_err = first.communicate(timeout=60)
        second_out, second_err = second.communicate(timeout=60)
        self.assertEqual(first.returncode, 0, first_err)
        self.assertEqual(second.returncode, 0, second_err)
        self.assertEqual(self.words(), ["wait 1", "merge 1", "wait 2", "merge 2"])

    def test_runs_started_together_on_a_lock_whose_holder_was_killed_are_never_inside_together(self):
        for trial in range(5):
            self.plant(1, 2, 3)
            shutil.rmtree(self.state / "waiting", ignore_errors=True)
            (self.state / "overlaps").unlink(missing_ok=True)
            holder = self.hold_lock()
            holder.kill()
            holder.wait()
            runs = [self.start(number, MERGE_WHEN_GREEN_POLL_SECONDS="0.01") for number in (1, 2, 3)]
            for run in runs:
                _, err = run.communicate(timeout=60)
                self.assertEqual(run.returncode, 0, f"trial {trial}: {err}")
            self.assertFalse((self.state / "overlaps").exists(), f"trial {trial}: two runs inside at once")
            self.assertEqual(sorted(w for w in self.words() if w.startswith("merge")), ["merge 1", "merge 2", "merge 3"])
            (self.state / "calls").unlink()

    def test_a_run_that_waits_for_the_lock_longer_than_its_limit_stops_and_names_the_holder(self):
        self.plant(1)
        holder = self.hold_lock()
        done = self.run_list(1, MERGE_WHEN_GREEN_LOCK_SECONDS="1", MERGE_WHEN_GREEN_POLL_SECONDS="0.1")
        self.assertEqual(done.returncode, 1, done.stderr)
        self.assertRegex(done.stderr, rf"still held by pid {holder.pid} after 1 s")
        self.assertNotIn("pr_wait 1", self.calls())

    def test_a_gh_call_that_hangs_is_stopped_after_its_limit_so_the_lock_is_freed(self):
        self.plant(1)
        started = time.monotonic()
        done = self.run_list(1, PLANT_HANG="1", MERGE_WHEN_GREEN_CALL_SECONDS="1")
        self.assertEqual(done.returncode, 1, done.stderr)
        self.assertLess(time.monotonic() - started, 20)
        self.assertIn("stopped after 1 s: command gh pr view", done.stderr)
        self.assertNotIn("pr_wait 1", self.calls())

    def test_the_timer_of_a_gh_call_holds_no_output_pipe_open_after_the_call_ends(self):
        # The timer's sleep outlives a timer killed before it set its trap; if it held the pipe
        # of `$(gh ...)`, that substitution would read until the sleep ended (300 s by default)
        # and the run would hold the lock all that time.
        self.plant(1)
        executable(self.root / "bin" / "sleep", SLEEP_STUB)
        done = self.run_list(1, MERGE_WHEN_GREEN_CALL_SECONDS="137")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertFalse((self.state / "timer_holds_pipe").exists(), "a call's timer holds stdout, stderr or the watcher's copy of stderr")
        self.assertTrue((self.state / "timer_ran").exists(), "no timer ran, so the stub saw nothing")

    def test_a_closed_pull_request_fails_at_once_while_another_run_holds_the_lock(self):
        self.plant(1, closed=(1,))
        self.hold_lock()
        done = self.run_list(1, MERGE_WHEN_GREEN_LOCK_SECONDS="3", MERGE_WHEN_GREEN_POLL_SECONDS="0.1")
        self.assertEqual(done.returncode, 1, done.stderr)
        self.assertIn("pull request 1: it is CLOSED on main", done.stderr)
        self.assertNotIn("waiting for another run", done.stderr)

    def test_a_number_listed_twice_fails_before_anything_is_merged(self):
        self.plant(1, 2)
        done = self.run_list(1, 2, 1)
        self.assertEqual(done.returncode, 1, done.stderr)
        self.assertIn("pull request 1: it is listed twice", done.stderr)
        self.assertEqual(self.words(), [])

    def test_a_later_pull_request_merges_main_in_checks_pushes_and_waits_again(self):
        self.plant(1, 2)
        (self.state / "ancestry").write_text("yes\nyes\nno\nyes\n")
        done = self.run_list(1, 2)
        self.assertEqual(done.returncode, 0, done.stderr)
        names = [
            (r"^pr_wait (\d)$", r"wait \1"), (r"^gh pr merge (\d) ", r"merge \1"), (r" merge --no-edit ", "merge-main"),
            (r"^check fast$", "check"), (r" push ", "push"),
        ]
        kept = [
            re.sub(r"^.*$", word, call) if "\\" not in word else re.sub(pattern + r".*$", word, call)
            for call in self.calls() for pattern, word in names if re.search(pattern, call)
        ]
        self.assertEqual(kept, ["wait 1", "merge 1", "merge-main", "check", "push", "wait 2", "merge 2"])


GIT_ENVIRONMENT = {
    "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
    "GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.invalid",
    "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.invalid",
}

REAL_GH_STUB = """#!/bin/bash
echo "gh $*" >> "$PLANT_DIR/calls"
head=$(git --git-dir="$PLANT_ORIGIN" rev-parse "refs/heads/$PLANT_BRANCH")
case "$1 $2" in
  "pr view")
    case "$*" in
      *closingIssuesReferences*) ;;
      *baseRefName*) echo "OPEN main $PLANT_BRANCH $head" ;;
      *) echo "$head" ;;
    esac ;;
  "pr merge") ;;
  *) echo "planted gh: unexpected $*" >&2; exit 9 ;;
esac
"""

REAL_CHECK = """#!/bin/bash
[ "$1" = fast ] || exit 2
if [ -e build/marker ]; then echo "check warm" >> "$PLANT_DIR/calls"; else echo "check cold" >> "$PLANT_DIR/calls"; fi
mkdir -p build
touch build/marker
"""

KEPT_CALLS = ("check", "pr_wait", "gh pr merge")


@unittest.skipUnless(RUNNABLE, "merge_when_green.sh needs bash and git")
class MergeWhenGreenOnRealGitTest(unittest.TestCase):
    """The script on the machine's git, a local bare origin and a clone of it as the caller's
    repository: a pull request branch (BRANCH) one commit ahead of main."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="genesis-merge-when-green-real-")
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.origin = self.root / "origin.git"
        self.clone = self.root / "repository"
        self.worktree = self.root / "merge-worktree"
        self.state = self.root / "state"
        self.caller = self.root / "caller"
        for folder in (self.state, self.caller):
            folder.mkdir()
        self.git("init", "-q", "--bare", "-b", "main", str(self.origin), cwd=self.root)
        self.git("init", "-q", "-b", "main", str(self.clone), cwd=self.root)
        self.git("remote", "add", "origin", str(self.origin), cwd=self.clone)
        executable(self.clone / "check", REAL_CHECK)
        (self.clone / ".gitignore").write_text("build/\n")
        (self.clone / "shared.txt").write_text("base\n")
        self.commit("base", "check", ".gitignore", "shared.txt")
        self.git("push", "-q", "origin", "main", cwd=self.clone)
        self.git("switch", "-q", "-c", BRANCH, cwd=self.clone)
        (self.clone / "feature.txt").write_text("feature\n")
        self.commit("feature", "feature.txt")
        self.git("push", "-q", "origin", BRANCH, cwd=self.clone)
        self.git("switch", "-q", "main", cwd=self.clone)
        executable(self.root / "bin" / "gh", REAL_GH_STUB)
        executable(self.clone / "scripts" / "workflow" / "pr_wait.sh", PR_WAIT_STUB)
        shutil.copyfile(SCRIPT, self.clone / "scripts" / "workflow" / "merge_when_green.sh")
        shutil.copyfile(LOCK_HELPER, self.clone / "scripts" / "workflow" / "merge_lock.py")

    def git(self, *args: str, cwd: Path) -> str:
        done = subprocess.run(
            ["git", *args], cwd=cwd, capture_output=True, text=True, env={**os.environ, **GIT_ENVIRONMENT},
        )
        self.assertEqual(done.returncode, 0, f"git {' '.join(args)}: {done.stderr}")
        return done.stdout.strip()

    def commit(self, message: str, *files: str) -> None:
        self.git("add", *files, cwd=self.clone)
        self.git("commit", "-q", "-m", message, cwd=self.clone)

    def move_main(self, file: str, text: str) -> None:
        """A new commit on origin's main that changes `file`."""
        self.git("switch", "-q", "main", cwd=self.clone)
        (self.clone / file).write_text(text)
        self.commit(f"main changes {file}", file)
        self.git("push", "-q", "origin", "main", cwd=self.clone)

    def run_script(self) -> subprocess.CompletedProcess:
        environment = {
            **os.environ, **GIT_ENVIRONMENT, "PATH": f"{self.root / 'bin'}:{os.environ['PATH']}",
            "PLANT_DIR": str(self.state), "PLANT_ORIGIN": str(self.origin), "PLANT_BRANCH": BRANCH,
            "MERGE_WHEN_GREEN_POLL_SECONDS": "0", "MERGE_WHEN_GREEN_WORKTREE": str(self.worktree),
            "TMPDIR": str(self.root),
        }
        (self.state / "calls").unlink(missing_ok=True)
        done = subprocess.run(
            ["bash", str(self.clone / "scripts" / "workflow" / "merge_when_green.sh"), "7"],
            capture_output=True, text=True, env=environment, cwd=self.caller,
        )
        calls = self.state / "calls"
        done.calls = calls.read_text().splitlines() if calls.exists() else []
        return done

    def origin_branch(self) -> str:
        return self.git("rev-parse", f"refs/heads/{BRANCH}", cwd=self.origin)

    def assert_origin_branch_holds_main(self) -> None:
        self.git("merge-base", "--is-ancestor", "refs/heads/main", f"refs/heads/{BRANCH}", cwd=self.origin)

    def test_main_moving_is_merged_into_the_branch_and_the_next_run_reuses_the_warm_worktree(self):
        self.move_main("main_only.txt", "one\n")
        first = self.run_script()
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assert_origin_branch_holds_main()
        pushed = self.origin_branch()
        self.assertEqual(len(self.git("rev-list", "--parents", "-n", "1", pushed, cwd=self.origin).split()), 3)
        self.assertEqual(
            [c for c in first.calls if c.startswith(KEPT_CALLS)],
            ["check cold", "pr_wait 7", f"gh pr merge 7 --merge --match-head-commit {pushed}"],
        )
        self.assertTrue((self.worktree / "build" / "marker").exists(), "the worktree's build was not kept")

        self.move_main("main_only.txt", "two\n")
        (self.worktree / "feature.txt").write_text("uncommitted\n")
        (self.worktree / "junk.txt").write_text("untracked\n")
        second = self.run_script()
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assert_origin_branch_holds_main()
        self.assertEqual(
            [c for c in second.calls if c.startswith(KEPT_CALLS)],
            ["check warm", "pr_wait 7", f"gh pr merge 7 --merge --match-head-commit {self.origin_branch()}"],
        )
        self.assertEqual(self.git("status", "--porcelain", cwd=self.worktree), "")
        self.assertEqual((self.worktree / "feature.txt").read_text(), "feature\n")
        self.assertFalse((self.worktree / "junk.txt").exists())
        listed = self.git("worktree", "list", "--porcelain", cwd=self.clone).count("worktree ")
        self.assertEqual(listed, 2, "the run made a second worktree instead of reusing the first")
        self.assertEqual(list(self.caller.iterdir()), [])
        self.assertEqual(self.git("branch", "--show-current", cwd=self.clone), "main")

    def test_a_branch_stacked_on_the_one_main_just_merged_is_not_merged_and_checked_again(self):
        self.git("switch", "-q", "-c", "lower", "main", cwd=self.clone)
        (self.clone / "lower.txt").write_text("lower\n")
        self.commit("lower", "lower.txt")
        self.git("switch", "-q", BRANCH, cwd=self.clone)
        self.git("merge", "-q", "--no-edit", "lower", cwd=self.clone)
        self.git("push", "-q", "origin", BRANCH, cwd=self.clone)
        self.git("switch", "-q", "main", cwd=self.clone)
        self.git("merge", "-q", "--no-ff", "--no-edit", "lower", cwd=self.clone)
        self.git("push", "-q", "origin", "main", cwd=self.clone)
        head = self.origin_branch()
        done = self.run_script()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(
            [c for c in done.calls if c.startswith(KEPT_CALLS)],
            ["pr_wait 7", f"gh pr merge 7 --merge --match-head-commit {head}"],
        )
        self.assertEqual(self.origin_branch(), head, "a merge of main was pushed although it changes nothing")

    def test_a_main_that_took_a_change_back_is_merged_in_because_ci_may_have_tested_the_change(self):
        self.move_main("shared.txt", "changed\n")
        self.move_main("shared.txt", "base\n")
        done = self.run_script()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assert_origin_branch_holds_main()
        self.assertIn("check cold", done.calls)

    def test_a_conflict_with_main_pushes_nothing_and_leaves_the_worktree_clean(self):
        self.git("switch", "-q", BRANCH, cwd=self.clone)
        (self.clone / "shared.txt").write_text("branch\n")
        self.commit("branch changes shared", "shared.txt")
        self.git("push", "-q", "origin", BRANCH, cwd=self.clone)
        self.move_main("shared.txt", "main\n")
        before = self.origin_branch()
        done = self.run_script()
        self.assertEqual(done.returncode, 1)
        self.assertIn("shared.txt", done.stderr)
        self.assertEqual(self.origin_branch(), before)
        self.assertFalse(any(c.startswith(KEPT_CALLS) for c in done.calls), done.calls)
        self.assertEqual(self.git("status", "--porcelain", cwd=self.worktree), "")
        self.assertEqual(self.git("rev-parse", "HEAD", cwd=self.worktree), before)

    def test_a_folder_at_the_worktree_path_that_belongs_to_another_repository_is_refused(self):
        self.worktree.mkdir()
        self.git("init", "-q", cwd=self.worktree)
        done = self.run_script()
        self.assertEqual(done.returncode, 1)
        self.assertIn("not a worktree of", done.stderr)
        self.assertFalse(any(c.startswith(KEPT_CALLS) for c in done.calls), done.calls)
        self.assertFalse((self.worktree / "build").exists())


if __name__ == "__main__":
    unittest.main()
