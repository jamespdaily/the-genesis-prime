"""The shape of .github/workflows/check.yml: one job per part of ./check, and the gate.

The standard library has no YAML reader, so the tests read the file by its layout: a job is
a key at two spaces, a step a dash at six, a matrix leg one flow-style line
`- {name: PART}` (`fast: true` for a part of ./check fast). What the legs and the gate do
with a result is tested where it is decided: scripts/workflow/ci_gate.py (test_ci_gate.py), `./check part`
and `./check scope` (test_check_script.py), scripts/workflow/pr_wait.sh (test_pr_wait.py).

Run: python3.13 -I -m unittest discover -s scripts/setup -p 'test_check_workflow.py'
"""

import os
import re
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent.parent
WORKFLOW = REPOSITORY / ".github" / "workflows" / "check.yml"
NIGHTLY = REPOSITORY / ".github" / "workflows" / "nightly.yml"
TOOLCHAIN = REPOSITORY / ".github" / "actions" / "toolchain" / "action.yml"
DATA_SETUP = REPOSITORY / ".github" / "actions" / "data-setup" / "action.yml"
CHECK = REPOSITORY / "check"

# What every step of a leg that a light change skips carries (see LIGHT below).
LIGHT = "matrix.fast || needs.scope.outputs.light != 'true'"
# What every step of a leg that a change no bot reads skips carries: a leg marked `bots` stops, and any other leg
# (whose `matrix.bots` is empty) and a run with no verdict (a push to main, where the scope job is skipped and its
# output is empty) go on.
BOT_FREE = "!(matrix.bots && needs.scope.outputs.bot_free == 'true')"
# The same for the leg marked `spawns` and a change that cannot move the counts of the stored creatures.
SPAWN_FREE = "!(matrix.spawns && needs.scope.outputs.spawn_free == 'true')"


def without_comments(text: str) -> str:
    return "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("#"))


def job(name: str, workflow: Path = WORKFLOW) -> str:
    """The text of the job `name` of the workflow, comments left out."""
    text = without_comments(workflow.read_text())
    found = re.search(r"(?ms)^  %s:\n(.*?)(?=^  [A-Za-z][A-Za-z-]*:\n|\Z)" % re.escape(name), text)
    assert found, "%s has no job %s" % (workflow.name, name)
    return found.group(1)


def steps(text: str, indent: int = 6) -> list[str]:
    """The steps of a job or a composite action: the text of each `- ` entry at `indent` spaces."""
    parts = re.split(r"(?m)^ {%d}- " % indent, text)
    return [part for part in parts[1:]]


def field(step: str, key: str) -> str:
    found = re.search(r"(?m)^\s*(?:- )?%s: ?(.*)$" % re.escape(key), step)
    return found.group(1).strip() if found else ""


def command(step: str) -> str:
    """What the step does, without its name, id, condition or retry setting."""
    return "\n".join(
        line for line in step.splitlines()
        if not re.match(r"\s*(name|id|if|continue-on-error):", line)).strip()


def step_named(step_list: list[str], name: str) -> str:
    found = [step for step in step_list if field(step, "name") == name]
    assert len(found) == 1, "one step is named %r: %s" % (name, found)
    return found[0]


def script_variable(name: str) -> list[str]:
    found = re.findall(r'(?m)^%s="([^"]*)"$' % name, CHECK.read_text())
    assert len(found) == 1, found
    return found[0].split()


# One matrix leg of the job `part`: its name, and the marks `fast: true`, `bots: true` and `spawns: true`.
LEG = re.compile(r"(?m)^\s+- \{name: ([^,}]+?)(, fast: true)?(, bots: true)?(?:, spawns: true)?\}$")


def legs() -> list[tuple[str, bool]]:
    """The (name, fast) of each matrix leg of the job `part`."""
    return [(name.strip(), bool(fast)) for name, fast, _ in LEG.findall(job("part"))]


def bot_legs() -> list[str]:
    """The names of the legs marked `bots: true`: the legs a change that no bot reads skips."""
    return [name.strip() for name, _, bots in LEG.findall(job("part")) if bots]


def parts_without_a_leg() -> list[str]:
    """The parts of the full check that no leg of the pull request run names: literal-area (reported inside the legs
    that record a peak) and migrations (a prerequisite squirrel runs) are the known exceptions."""
    named = {word for name, _ in legs() for word in name.split()}
    named.add("gleam-test")
    return [part for part in script_variable("full_parts") if part not in named and part not in ("literal-area", "migrations")]


def header_lines() -> list[str]:
    """The comment block that opens ./check, without its leading `# `."""
    lines = []
    for line in CHECK.read_text().splitlines():
        if not line.startswith("#"):
            break
        lines.append(line[2:] if line.startswith("# ") else line[1:])
    return lines


# One CI-only row of the header: the job, the seconds it costs on CI, the seconds measured in a run, the run, and why
# ./check fast does not run it.
CI_ONLY_ROW = re.compile(r"^  ([a-z][a-z0-9 -]*): (\d+) s, measured (\d+) s in run (\d+), (.+)$")


def ci_only_rows() -> list[tuple[str, int, int, str, str]]:
    """The (job, seconds, measured seconds, run, reason) of each CI-only row of the header of ./check."""
    rows = [CI_ONLY_ROW.match(line) for line in header_lines()]
    return [(row[1], int(row[2]), int(row[3]), row[4], row[5]) for row in rows if row]


def check_jobs() -> list[str]:
    """Every job of check.yml, a leg of the part job by the part it runs (a shard by its part's name)."""
    others = [name for name in re.findall(r"(?m)^  ([A-Za-z][A-Za-z-]*):$", job_names(WORKFLOW)) if name != "part"]
    parts = {word for name, _ in legs() for word in name.split() if "/" not in word}
    return others + sorted(parts)


def nightly_jobs() -> list[str]:
    return re.findall(r"(?m)^  ([A-Za-z][A-Za-z-]*):$", job_names(NIGHTLY))


def nightly_part(name: str) -> str:
    """The one part the nightly job `name` runs: the argument of its `./check part` step."""
    runs = [field(step, "run") for step in steps(job(name, NIGHTLY)) if "./check" in field(step, "run")]
    assert len(runs) == 1 and runs[0].startswith("./check part "), "%s runs one part: %s" % (name, runs)
    return runs[0][len("./check part "):].split()[0]


class CheckWorkflowTest(unittest.TestCase):
    def test_every_part_of_the_full_check_has_a_leg_and_the_gleam_test_legs_are_every_shard_of_one_count(self):
        # A part that another part runs as a prerequisite has no leg of its own (migrations, run by squirrel),
        # a leg may name several parts (the fast ones format and fact-checker, one leg), and world-data
        # runs in the nightly only.
        parts = [part for part in script_variable("full_parts") if part not in ("literal-area", "migrations", "world-data")]
        names = [name for name, _ in legs()]
        self.assertEqual(sorted(word for name in names if not name.startswith("gleam-test ") for word in name.split()),
                         sorted([part for part in parts if part != "gleam-test"] + script_variable("selected_parts")),
                         "a leg for each part of ./check, none for literal-area (it is reported inside the legs that record a peak)")
        shards = [re.fullmatch(r"gleam-test (\d+)/(\d+)", name) for name in names if name.startswith("gleam-test ")]
        self.assertTrue(shards and all(shards), names)
        counts = {int(shard.group(2)) for shard in shards}
        self.assertEqual(len(counts), 1, "one count of shards")
        self.assertEqual(sorted(int(shard.group(1)) for shard in shards), list(range(1, counts.pop() + 1)))

    def test_the_merged_fast_leg_is_marked_fast_so_a_light_change_still_runs_it(self):
        merged = [(name, fast) for name, fast in legs() if " " in name and not name.startswith("gleam-test ")]
        self.assertEqual(merged, [("format fact-checker", True)])
        words = [word for name, fast in legs() if fast for word in name.split()]
        self.assertEqual(words, script_variable("fast_parts"), "every fast part runs on a light change, in one leg or its own")

    def test_every_check_job_is_fast_part_or_named_ci_only(self):
        fast = set(script_variable("fast_parts")) | set(script_variable("fast_tag_parts")) | set(script_variable("fast_other_parts"))
        named = [name for name, *_ in ci_only_rows()]
        self.assertEqual(len(named), len(set(named)), "each CI-only job is named once")
        jobs = check_jobs()
        for name in jobs:
            with self.subTest(name):
                self.assertTrue(name in fast or name in named, "%s is neither a part of ./check fast nor named CI-only in its header" % name)
        for name in named:
            with self.subTest(name):
                self.assertIn(name, jobs, "the header names a job that check.yml lacks")
                self.assertNotIn(name, fast, "a part of ./check fast is not CI-only")

    def test_ci_only_seconds_within_three_times_measured(self):
        rows = ci_only_rows()
        self.assertTrue(rows, "the header lists the CI-only jobs")
        for name, seconds, measured, run, reason in rows:
            with self.subTest(name):
                self.assertLessEqual(measured, seconds, "the cost named is not under what the run measured")
                self.assertLessEqual(seconds, 3 * measured, "the cost named is within three times the measured time")
                self.assertGreater(len(reason), 20, "the row says why it is not in ./check fast")

    def test_a_failed_leg_does_not_cancel_the_other_legs(self):
        self.assertRegex(job("part"), r"(?m)^    strategy:\n      fail-fast: false$")

    def test_the_gate_job_is_named_check_needs_the_part_job_and_runs_when_a_part_fails(self):
        gate = job("check")
        self.assertEqual(field(gate, "name"), "check")
        self.assertEqual(field(gate, "needs"), "[tested, scope, tools, part]")
        self.assertIn("!cancelled()", field(gate, "if"))
        self.assertEqual(field(gate, "if"), field(job("part"), "if"), "the gate is skipped only when the part job is")
        self.assertIn("python3 -I scripts/workflow/ci_gate.py", gate)
        self.assertIn("NEEDS: ${{ toJSON(needs) }}", gate, "the needs reach the script through the environment, not its text")
        leg_names = [name for name, _ in legs()]
        for reserved in ("check", "repeat", "tools"):
            self.assertNotIn(reserved, leg_names, "a leg named like a required check would stand in for it")
        self.assertEqual(field(job("part"), "name"), "${{ matrix.name }}")

    def test_the_tools_job_compares_a_pull_request_with_its_base_for_changed_migrations(self):
        tools = job("tools")
        self.assertEqual(field(tools, "fetch-depth"), "2", "the first parent of the merge commit must be fetched")
        guard = step_named(steps(tools), "No migration of the base is changed")
        self.assertEqual(field(guard, "if"), "${{ github.event_name == 'pull_request' }}")
        self.assertEqual(field(guard, "run"), "python3.13 -I scripts/data/migration_base.py HEAD^1")

    def test_the_tools_job_runs_the_cited_things_tool_with_a_token_and_no_scope_condition(self):
        permissions = re.search(r"(?ms)^permissions:\n(.*?)(?=^\S)", without_comments(WORKFLOW.read_text()))
        self.assertIn("issues: read", permissions.group(1), "the tool reads the state of each cited issue")
        tools = steps(job("tools"))
        step = next((step for step in tools if "scripts/workflow/cited_things.py" in step), None)
        self.assertIsNotNone(step, "the tools job has a step that runs the cited-things tool")
        self.assertEqual(field(step, "GH_TOKEN"), "${{ github.token }}")
        self.assertEqual(field(step, "if"), "", "it runs on every pull request, guidance-only ones too")
        self.assertIn("python3.13 -I scripts/workflow/cited_things.py", step)
        tests = next(index for index, each in enumerate(tools) if field(each, "name") == "Tests of the scripts")
        self.assertGreater(tools.index(step), tests, "it runs after the tests of the scripts")

    def restore_step(self) -> str:
        found = steps(without_comments(TOOLCHAIN.read_text()), indent=4)
        return step_named(found, "Restore the Gleam build")

    def test_the_gleam_cache_key_ends_with_the_commit_and_the_restore_prefix_is_the_key_without_it(self):
        restore = self.restore_step()
        key = field(restore, "key")
        self.assertTrue(key.endswith("-${{ github.sha }}"), "a key that holds only the manifests is never new, so no run saves a newer build: " + key)
        self.assertEqual(field(restore, "restore-keys"), key[: -len("${{ github.sha }}")],
                         "a run with no cache of its own commit restores the newest build of the same manifests, OTP and image")

    def test_the_restore_prefix_holds_the_manifest_hash_the_otp_version_and_the_image(self):
        prefix = field(self.restore_step(), "restore-keys")
        for part in ("${{ runner.os }}", "${{ env.IMAGE_OS }}", "${{ env.OTP_VERSION }}", "${{ hashFiles('manifest.toml', 'gleam.toml') }}"):
            self.assertIn(part, prefix, "a build of other dependencies, another OTP or another image must not restore")
        self.assertTrue(prefix.startswith("gleam-build-") and prefix.endswith("-"), prefix)

    def test_the_gleam_build_leg_saves_the_cache_on_a_pull_request_and_a_push_and_no_other_leg_saves(self):
        saves = [step for step in steps(job("part")) if "actions/cache/save" in step]
        self.assertEqual(len(saves), 1, saves)
        condition = field(saves[0], "if")
        self.assertIn("matrix.name == 'gleam-build'", condition, "no other leg saves")
        self.assertNotIn("github.event_name", condition, "a pull request saves as a push does")
        self.assertIn("!cancelled()", condition, "a cancelled run saves nothing: a newer push cancels often and each save is one entry against the cache limit")
        self.assertNotIn("always()", condition)
        self.assertEqual(field(saves[0], "key"), "${{ steps.toolchain.outputs.gleam-cache-key }}")
        output = field(without_comments(TOOLCHAIN.read_text()).split("outputs:")[1].split("gleam-cache-key:")[1], "value")
        self.assertEqual(output, "${{ steps.gleam.outputs.cache-primary-key }}")
        self.assertTrue(field(self.restore_step(), "key").endswith("-${{ github.sha }}"),
                        "the key the leg saves under is new for each commit, so each pull request push saves")

    def test_a_light_change_runs_only_the_fast_legs_and_the_gate_passes(self):
        self.assertEqual([word for name, fast in legs() if fast for word in name.split()], script_variable("fast_parts"),
                         "the legs a light change runs are the parts of ./check fast")
        scope = job("scope")
        self.assertIn("pull_request", field(scope, "if"), "a push to main has no changed files to read, so every leg runs")
        self.assertIn("./check scope HEAD^1", scope)
        self.assertEqual(field(job("part"), "needs"), "[tested, scope]")
        self.assertIn("scope", field(job("check"), "needs"), "the gate reads the light verdict, to record no tree for a light run")
        every_step = steps(job("part"))
        for step in every_step:
            label = field(step, "name") or field(step, "uses") or field(step, "run")
            retry = re.search(r"steps\.(\w+)\.outcome == 'failure'", field(step, "if"))
            if retry:
                # A retry follows a step that was skipped (outcome skipped) or ran.
                self.assertTrue(
                    any(field(first, "id") == retry.group(1) and LIGHT in field(first, "if") for first in every_step), label)
            elif "actions/cache/save" in step:
                # Guarded by the gleam-build leg, which every light change runs.
                self.assertIn(("gleam-build", True), legs())
            else:
                self.assertIn(LIGHT, field(step, "if"), label)
        self.assertEqual(field(step_named(every_step, "Check the part"), "run"), "./check part ${{ matrix.name }}")

    def test_a_part_that_keeps_using_cpu_is_stopped_by_the_check_before_the_job_times_out(self):
        # The cold setup takes 191 s (3 minutes 11 seconds, run 40316762854), the comment on the
        # part job; the check then runs until its wall cap, and GitHub kills the job at its timeout.
        part = job("part")
        timeout_seconds = 60 * int(field(part, "timeout-minutes"))
        cap = field(part, "GENESIS_CHECK_WALL_CAP_SECONDS").strip('"')
        self.assertTrue(cap, "the part job sets GENESIS_CHECK_WALL_CAP_SECONDS, whose default of 10 budgets is over the timeout")
        self.assertLess(191 + int(cap), timeout_seconds)

    def test_the_oracle_venv_is_built_in_the_client_suite_leg_only_and_each_other_leg_is_marked_to_skip_it(self):
        every_step = steps(job("part"))
        builds = [step for step in every_step if field(step, "run") == "scripts/setup/oracle_venv.sh"]
        firsts = [step for step in builds if ".outcome ==" not in field(step, "if")]
        self.assertEqual(len(firsts), 1, "the venv is built by one step, and the other build step is its retry")
        condition = field(firsts[0], "if")
        for part in ("env.GENESIS_NO_CLIENT != '1'", "matrix.name == 'client-suite'", LIGHT):
            self.assertIn(part, condition)
        # The leg tells the setup action whether it builds the venv, and the action's unpack step marks the others.
        setup = step_named(every_step, "Set up the database and the client's data")
        self.assertEqual(field(setup, "oracle"), "${{ matrix.name == 'client-suite' }}")
        unpack = step_named(setup_steps(), "Unpack the client's data")
        marks = [line.strip() for line in unpack.splitlines() if "GENESIS_NO_ORACLE=1" in line]
        self.assertEqual(len(marks), 1, marks)
        for name, _ in legs():
            with self.subTest(name):
                oracle = "true" if name == "client-suite" else "false"
                done = subprocess.run(["sh", "-c", marks[0].replace("${{ inputs.oracle }}", oracle)], capture_output=True, text=True, check=True)
                self.assertEqual(done.stdout.split(), [] if name == "client-suite" else ["GENESIS_NO_ORACLE=1"])

    def test_each_network_setup_step_is_retried_once(self):
        # (the steps, the step) whose network call can fail once and succeed on the next try; a second
        # failure fails the job: the retry has no continue-on-error.
        leg_steps = steps(job("part"))
        toolchain = steps(without_comments(TOOLCHAIN.read_text()), indent=4)
        rows = [
            (leg_steps, step_named(leg_steps, "Build the oracle's Python venv"), "pip's download of the oracle's wheel"),
            (toolchain, next(step for step in toolchain if field(step, "id") == "beam"), "the toolchain's release downloads"),
        ]
        for step_list, first, why in rows:
            with self.subTest(why):
                self.assertEqual(field(first, "continue-on-error"), "true")
                identifier = field(first, "id")
                self.assertTrue(identifier)
                retries = [
                    step for step in step_list
                    if "steps.%s.outcome == 'failure'" % identifier in field(step, "if") and command(step) == command(first)]
                self.assertEqual(len(retries), 1, "one retry that does the same")
                self.assertEqual(field(retries[0], "continue-on-error"), "", "a second failure fails the job")
                self.assertGreater(step_list.index(retries[0]), step_list.index(first))
        # The script tries again itself, with a time limit on each try (test_client_data.py): a checkout step has none.
        fetch = step_named(setup_steps(), "Fetch the client's data")
        self.assertTrue(field(fetch, "run").startswith("scripts/data/client_data.sh fetch "))
        self.assertEqual(field(fetch, "continue-on-error"), "")
        self.assertEqual([step for step in setup_steps() if "actions/checkout" in field(step, "uses")], [])

    def test_the_postgres_start_and_the_llvm_install_run_their_function_a_second_time_where_the_first_fails(self):
        for name, function in (("Start Postgres", "start_postgres"), ("Install llvm-objdump", "install_llvm")):
            with self.subTest(name):
                step = step_named(setup_steps(), name)
                self.assertRegex(field_block(step, "run"), r"(?m)^\s*%s \|\| %s$" % (function, function))
                self.assertEqual(field(step, "continue-on-error"), "", "a second failure fails the job")

    def test_postgres_starts_in_one_place_and_never_waits_for_the_runners_disk(self):
        start = field_block(step_named(setup_steps(), "Start Postgres"), "run")
        for setting in ("fsync=off", "full_page_writes=off", "synchronous_commit=off"):
            with self.subTest(setting):
                self.assertIn(" -c %s" % setting, start)
        for workflow in WORKFLOW.parent.glob("*.yml"):
            with self.subTest(workflow.name):
                self.assertNotRegex(without_comments(workflow.read_text()), r"image: *\S*postgres",
                                    "a service container takes no settings: use data-setup")

    def test_an_installed_llvm_objdump_runs_no_apt_and_a_missing_one_runs_each_apt_call_under_a_time_limit(self):
        # (whether the runner has the tool, the commands sent to sudo, how many of them are apt's)
        path = "/usr/lib/llvm-18/bin/llvm-objdump"
        script = field_block(step_named(setup_steps(), "Install llvm-objdump"), "run")
        self.assertIn(path, script)
        for installed, apt_calls in ((True, 0), (False, 2)):
            with self.subTest(installed=installed), tempfile.TemporaryDirectory() as folder:
                sudo, objdump = Path(folder, "sudo"), Path(folder, "llvm-objdump")
                sudo.write_text('#!/bin/sh\necho "$@" >> "%s/calls"\n' % folder)
                sudo.chmod(0o755)
                if installed:
                    objdump.write_text("#!/bin/sh\n")
                    objdump.chmod(0o755)
                subprocess.run(
                    ["bash", "-e", "-c", textwrap.dedent(script).replace(path, str(objdump))], check=True,
                    env={"PATH": "%s:/usr/bin:/bin" % folder, "GITHUB_ENV": str(Path(folder, "env"))})
                calls = Path(folder, "calls").read_text().splitlines() if Path(folder, "calls").exists() else []
                apt = [call for call in calls if "apt-get" in call]
                self.assertEqual(len(apt), apt_calls, calls)
                for call in apt:
                    self.assertRegex(call, r"^timeout -k 10 \d+ apt-get ")
                self.assertEqual(Path(folder, "env").read_text(), "GENESIS_LLVM_OBJDUMP=%s\n" % objdump)

    def test_the_parts_with_no_pull_request_leg_are_world_data_and_nothing_else(self):
        self.assertEqual(parts_without_a_leg(), ["world-data"],
                         "the whole-data sweeps run in the nightly; every other part has a leg (literal-area and migrations are the known exceptions)")

    def scope_step(self) -> str:
        found = [step for step in steps(job("scope")) if "./check scope" in step]
        self.assertEqual(len(found), 1, found)
        return found[0]

    def test_the_scope_job_gives_the_bot_verdict_and_a_failed_verdict_leaves_the_bot_legs_to_run(self):
        script = textwrap.dedent(field_block(self.scope_step(), "run"))
        self.assertIn("./check bot-scope HEAD^1", script)
        self.assertEqual(field(job("scope"), "spawn_free"), "${{ steps.scope.outputs.spawn_free }}", "the job passes the verdict on as an output")
        self.assertEqual(field(job("scope"), "bot_free"), "${{ steps.scope.outputs.bot_free }}", "the job passes the verdict on as an output")
        # (status of ./check scope, of ./check bot-scope, of ./check spawn-scope, the outputs written, the job's status, why)
        rows = [
            (0, 0, 0, ["light=true", "bot_free=true", "spawn_free=true"], 0, "a light change is bot-free too"),
            (1, 0, 1, ["bot_free=true"], 0, "a change no bot reads that is not light"),
            (1, 1, 0, ["spawn_free=true"], 0, "a change a bot may read that moves no count"),
            (1, 1, 1, [], 0, "a change a bot may read sets no output, and the legs run"),
            (2, 0, 0, None, 2, "a failed scope mode fails the job, which leaves every leg to run"),
            (1, 2, 0, None, 2, "a failed bot-scope mode fails the job"),
            (1, 1, 2, None, 2, "a failed spawn-scope mode fails the job"),
        ]
        for light, bots, spawns, outputs, status, why in rows:
            with self.subTest(why), tempfile.TemporaryDirectory() as folder:
                stub = Path(folder) / "check"
                stub.write_text('#!/bin/sh\ncase "$1" in scope) exit %d ;; bot-scope) exit %d ;; spawn-scope) exit %d ;; esac\nexit 99\n' % (light, bots, spawns))
                stub.chmod(0o755)
                written = Path(folder) / "output"
                written.write_text("")
                done = subprocess.run(
                    ["bash", "-e", "-c", script], cwd=folder, capture_output=True, text=True,
                    env={"PATH": os.environ["PATH"], "GITHUB_OUTPUT": str(written)})
                self.assertEqual(done.returncode, status, done.stdout + done.stderr)
                if outputs is not None:
                    self.assertEqual(written.read_text().split(), outputs)

    def test_every_step_of_a_bot_measure_leg_is_skipped_on_a_bot_free_change_and_no_other_leg_reads_the_verdict(self):
        part = job("part")
        self.assertNotIn("matrix", field(part, "if"), "the matrix context is not available in a job's if, so each step skips")
        every_step = steps(part)
        for step in every_step:
            label = field(step, "name") or field(step, "uses") or field(step, "run")
            condition = field(step, "if")
            if re.search(r"steps\.\w+\.outcome == 'failure'", condition) or "actions/cache/save" in step:
                continue  # a retry follows its first step, which skips; the save is the gleam-build leg's
            with self.subTest(label):
                self.assertIn(BOT_FREE, condition)
        for name in ("tested", "tools", "check", "repeat", "warm-caches"):
            self.assertNotIn("bot_free", job(name), "no job but the part job reads the verdict: %s" % name)

    def test_a_bot_measure_leg_runs_when_there_is_no_verdict_as_on_a_push_to_main(self):
        scope = job("scope")
        self.assertEqual(field(scope, "if"), "${{ github.event_name == 'pull_request' }}", "the verdict exists on a pull request only")
        for step in steps(job("part")):
            condition = field(step, "if")
            if BOT_FREE in condition:
                # `needs.scope.outputs.bot_free` is empty when scope is skipped, which is not 'true': the leg is not stopped.
                self.assertNotIn("bot_free != ", condition)
                self.assertNotIn("bot_free == ''", condition)
        self.assertIn(BOT_FREE, field(step_named(steps(job("part")), "Check the part"), "if"))

    def test_every_step_of_the_spawn_counts_leg_is_skipped_on_a_change_that_moves_no_count(self):
        marked = re.findall(r"(?m)^\s+- \{name: ([^,}]+?), spawns: true\}$", job("part"))
        self.assertEqual(marked, script_variable("selected_parts"))
        for step in steps(job("part")):
            condition = field(step, "if")
            if re.search(r"steps\.\w+\.outcome == 'failure'", condition) or "actions/cache/save" in step:
                continue  # as the bot-measure legs' steps are read
            with self.subTest(field(step, "name") or field(step, "uses") or field(step, "run")):
                self.assertIn(SPAWN_FREE, condition)

    def test_only_the_two_bot_measure_legs_carry_the_bots_mark_and_no_fast_leg_does(self):
        self.assertEqual(bot_legs(), ["bot-measure-exile", "bot-measure-dominion"])
        self.assertEqual([name for name, fast in legs() if fast and name in bot_legs()], [], "a fast leg always runs on a light change")

    def test_the_pull_request_run_has_no_path_filter_so_the_required_checks_always_report(self):
        triggers = re.search(r"(?ms)^on:\n(.*?)(?=^\S)", without_comments(WORKFLOW.read_text())).group(1)
        self.assertNotRegex(triggers, r"(?m)^\s+paths(-ignore)?:", "a workflow-level filter would leave `check` and `repeat` pending")
        for name in ("check", "repeat"):
            self.assertEqual(field(job(name), "name"), name, "branch protection requires the jobs named check and repeat")
            self.assertNotIn("scope.outputs", field(job(name), "if"), "%s reports whatever the change is" % name)


class NightlyWorkflowTest(unittest.TestCase):
    def test_the_nightly_runs_on_a_schedule_and_by_hand_and_on_no_pull_request_or_push(self):
        text = without_comments(NIGHTLY.read_text())
        triggers = re.search(r"(?ms)^on:\n(.*?)(?=^\S)", text)
        self.assertTrue(triggers, "the file has an `on:` block")
        self.assertRegex(triggers.group(1), r"(?m)^  schedule:\n    - cron: ")
        self.assertRegex(triggers.group(1), r"(?m)^  workflow_dispatch:")
        self.assertNotRegex(triggers.group(1), r"(?m)^  (pull_request|push):")

    def test_the_nightly_runs_the_world_data_part_with_the_whole_data_switch_and_no_other_part(self):
        nightly = job("world-data", NIGHTLY)
        self.assertRegex(nightly, r'(?m)^      fail-fast: false$', "a red share does not stop the others")
        runs = [field(step, "run") for step in steps(nightly) if "./check" in field(step, "run")]
        self.assertEqual(runs, ["./check part world-data ${{ matrix.share }}"])
        step = next(step for step in steps(nightly) if field(step, "run") == runs[0])
        self.assertEqual(field(step, "GENESIS_WHOLE_DATA"), '"1"')
        self.assertEqual(len(nightly_jobs()), 3, "the nightly is three jobs: the world data, in shares, and the two bot measures")

    def test_no_pull_request_leg_sets_the_whole_data_switch_but_for_the_spawn_count_tests(self):
        # The sweeps read whole files and take the nightly's three shares. The spawn-counts part sets the switch
        # for its two tests by name and for the zone tests' file, because a change that moves their counts or
        # their places was only seen after its merge.
        self.assertNotIn("GENESIS_WHOLE_DATA", WORKFLOW.read_text())
        set_in = [line.strip() for line in without_comments(CHECK.read_text()).splitlines() if "GENESIS_WHOLE_DATA" in line]
        self.assertEqual(set_in, ['test_run spawn-counts GENESIS_WHOLE_DATA=1 -- --test "$name" --json-report "$report" --no-color || status=1',
                                  'test_run spawn-counts GENESIS_WHOLE_DATA=1 -- "$zone_tests" --json-report "$report" --no-color || status=1'])
        self.assertEqual(len(script_variable("spawn_count_tests")), 2)

    def test_the_nightly_and_every_leg_set_up_the_database_and_the_client_through_one_action_and_repeat_none_of_its_steps(self):
        for workflow, jobs in ([(NIGHTLY, job(name, NIGHTLY)) for name in nightly_jobs()] + [(WORKFLOW, job("part"))]):
            with self.subTest(workflow.name):
                setup = step_named(steps(jobs), "Set up the database and the client's data")
                self.assertEqual(field(setup, "uses"), "./.github/actions/data-setup")
                self.assertEqual(field(setup, "client-data-key"), "${{ secrets.CLIENT_DATA_KEY }}")
                for name in ("Start Postgres", "Fetch the client's data", "Unpack the client's data", "Install llvm-objdump"):
                    self.assertNotIn("- name: %s\n" % name, without_comments(workflow.read_text()))
        nightly = step_named(steps(job("world-data", NIGHTLY)), "Set up the database and the client's data")
        self.assertEqual(field(nightly, "oracle"), "", "no leg of the nightly builds the oracle, so its check is marked to skip")

    def test_every_part_a_pull_request_can_skip_is_a_job_of_the_nightly(self):
        # The parts with no leg, and the legs a change no bot reads skips.
        skippable = set(parts_without_a_leg()) | set(bot_legs())
        self.assertIn("world-data", skippable)
        self.assertTrue(set(bot_legs()), "a pull request skips the bot legs")
        self.assertLessEqual(skippable, {nightly_part(name) for name in nightly_jobs()})

    def test_each_nightly_job_runs_one_part_and_only_the_world_data_job_sets_the_whole_data_switch(self):
        # GENESIS_WHOLE_DATA is read only by the tests tagged world_data (the test below), which the world-data part runs.
        for name in nightly_jobs():
            with self.subTest(name):
                part = nightly_part(name)
                step = next(step for step in steps(job(name, NIGHTLY)) if field(step, "run").startswith("./check part " + part))
                self.assertEqual(field(step, "GENESIS_WHOLE_DATA"), '"1"' if part == "world-data" else "")
                self.assertNotIn("GENESIS_WHOLE_DATA", job(name, NIGHTLY).replace(step, ""), "the switch is set on the step of the part")

    def test_each_nightly_job_stops_a_hung_part_before_its_timeout(self):
        # The cold setup takes 191 s (run 40316762854); the check then runs until its wall cap, and GitHub
        # kills the job at its timeout.
        for name in nightly_jobs():
            with self.subTest(name):
                body = job(name, NIGHTLY)
                cap = field(body, "GENESIS_CHECK_WALL_CAP_SECONDS").strip('"')
                self.assertTrue(cap, "the job sets the wall cap, whose default of 10 budgets is over the timeout")
                self.assertLess(191 + int(cap), 60 * int(field(body, "timeout-minutes")))

    def test_one_failed_nightly_job_does_not_stop_the_others(self):
        for name in nightly_jobs():
            self.assertEqual(field(job(name, NIGHTLY), "needs"), "", "%s waits for no job, so each runs whatever another does" % name)

    def test_the_nightly_runs_bot_measure_exile_and_bot_measure_dominion_each_in_a_job_of_its_own(self):
        for part in ("bot-measure-exile", "bot-measure-dominion"):
            with self.subTest(part):
                self.assertIn(part, nightly_jobs())
                self.assertEqual(nightly_part(part), part)
                self.assertNotIn("matrix", job(part, NIGHTLY))
        # Their tests run on the committed fixtures, so the jobs need no part of the client beyond the setup action every job uses.
        self.assertEqual(script_variable("full_tag_parts"), ["real-process", "bot-measure-exile", "bot-measure-dominion"])

    def test_the_nightly_fails_where_the_client_data_secret_is_missing(self):
        guard = [step for step in steps(job("world-data", NIGHTLY)) if "CLIENT_DATA_KEY" in step and "exit 1" in step]
        self.assertEqual(len(guard), 1, "a run with no secret must fail, not skip every sweep and pass")


def setup_steps() -> list[str]:
    """The steps of the action that sets up the database and the client's data."""
    return steps(without_comments(DATA_SETUP.read_text()), indent=4)


def field_block(step: str, key: str) -> str:
    """The lines of a block scalar field (`run: |`), from the line after the key on."""
    found = re.search(r"(?m)^\s*%s: \|\n((?:\s{2,}.*\n?)*)" % re.escape(key), step)
    return found.group(1) if found else ""


def job_names(workflow: Path) -> str:
    """The job keys of the workflow, one per line."""
    found = re.search(r"(?ms)^jobs:\n(.*)\Z", without_comments(workflow.read_text()))
    assert found, "%s has no jobs" % workflow.name
    return "\n".join(re.findall(r"(?m)^  [A-Za-z][A-Za-z-]*:$", found.group(1)))


if __name__ == "__main__":
    unittest.main()
