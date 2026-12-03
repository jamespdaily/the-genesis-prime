"""scripts/workflow/cited_things.py: a thing the guidance cites that does not exist fails the check.

Three layers, as scripts/workflow/test_ci_gate.py:
- `citations(file, text)` and `problems(citations, tracked, issue_states)` are pure: a file's text in,
  its citations out; the citations, the set of tracked paths and the state of each issue in, one
  `file:line: what` per problem out. `issue_states` is None when the issue lookup is not run
  (the problems that need no network).
- the command runs in a small git repo on a planted `gh` (PLANT_STATES, a line such as
  `5=OPEN,7=CLOSED`, names the numbers the planted GitHub knows; each other number comes back
  null with a NOT_FOUND error and exit status 1, as the real gh does; PLANT_FAIL_CALLS is
  the number of first calls that fail with exit status 1 and the message "plant boom";
  PLANT_EMPTY makes every call answer nothing). Every call's arguments are kept in PLANT_DIR/calls.
- the real tracked prose files of this repo, offline.

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_cited_things.py'
"""

import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPOSITORY = HERE.parent.parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import cited_things  # noqa: E402

SCRIPT = HERE / "cited_things.py"

GH_PLANT = '''#!%(python)s
import json, os, re, sys
plant = os.environ["PLANT_DIR"]
with open(plant + "/calls", "a") as calls:
    calls.write(" ".join(sys.argv[1:]) + "\\n")
count = len(open(plant + "/calls").read().splitlines())
if count <= int(os.environ.get("PLANT_FAIL_CALLS", "0")):
    sys.stderr.write("plant boom\\n")
    sys.exit(1)
if os.environ.get("PLANT_EMPTY"):
    sys.exit(0)
states = dict(pair.split("=") for pair in os.environ.get("PLANT_STATES", "").split(",") if pair)
found, errors = {}, []
for number in re.findall(r"number: ?(\\d+)", " ".join(sys.argv)):
    if number in states:
        found["i" + number] = {"__typename": "Issue", "state": states[number]}
    else:
        found["i" + number] = None
        errors.append({"type": "NOT_FOUND", "path": ["repository", "i" + number]})
answer = {"data": {"repository": found}}
if errors:
    answer["errors"] = errors
print(json.dumps(answer))
sys.exit(1 if errors else 0)
'''


def found(file: str, text: str, tracked=(), states=None) -> list[str]:
    return cited_things.problems(cited_things.citations(file, text), set(tracked), states)


def text_at(line: int, cited: str) -> str:
    return "\n" * (line - 1) + cited + "\n"


class CitationsTest(unittest.TestCase):
    def test_an_issue_number_the_lookup_does_not_know_is_a_problem_with_its_file_and_line(self):
        for cited in ("see #5 here", "see issue 5 here", "see issue #5 here", "see pull request 5 here",
                      "see PR 5 here", "see PR #5 here"):
            with self.subTest(cited=cited):
                problems = found("CLAUDE.md", text_at(3, cited), states={})
                self.assertEqual(len(problems), 1, problems)
                self.assertTrue(problems[0].startswith("CLAUDE.md:3: "), problems)
                self.assertIn("5", problems[0])
                self.assertEqual(found("CLAUDE.md", text_at(3, cited), states={5: "CLOSED"}), [])

    def test_an_open_marked_citation_of_a_closed_issue_is_a_problem(self):
        for cited, state, fails in (
                ("open #5", "CLOSED", True), ("open #5", "OPEN", False), ("open #5", "MERGED", True),
                ("open issue #5", "CLOSED", True), ("open issue #5", "OPEN", False),
                ("Open #5", "CLOSED", True), ("open `#5`", "CLOSED", True), ("open `#5`", "OPEN", False),
                ("open issue `#5`", "CLOSED", True)):
            with self.subTest(cited=cited, state=state):
                problems = found("CLAUDE.md", text_at(2, "Do " + cited + " first"), states={5: state})
                self.assertEqual(len(problems), 1 if fails else 0, problems)
                if fails:
                    self.assertTrue(problems[0].startswith("CLAUDE.md:2: "), problems)
                    self.assertIn(state.lower(), problems[0])

    def test_an_unmarked_citation_may_be_a_closed_issue_or_a_merged_pull_request(self):
        for cited, state in (("issue #5", "CLOSED"), ("#5", "CLOSED"), ("pull request 6", "MERGED"), ("PR 6", "CLOSED")):
            with self.subTest(cited=cited, state=state):
                number = int(cited.split()[-1].lstrip("#"))
                self.assertEqual(found("CLAUDE.md", "measured in " + cited, states={number: state}), [])

    def test_a_repo_path_must_be_tracked_and_a_skills_own_scripts_resolve_in_its_folder(self):
        skill = ".claude/skills/playing-live/SKILL.md"
        own = ".claude/skills/playing-live/scripts/session.sh"
        for file, cited, tracked, fails in (
                ("CLAUDE.md", "`scripts/missing.py`", [], True),
                ("CLAUDE.md", "`scripts/there.py`", ["scripts/there.py"], False),
                ("CLAUDE.md", "the `scripts/` folder", ["scripts/there.py"], False),
                ("CLAUDE.md", "`scripts/workflow` runs", ["scripts/workflow/a.py"], False),
                ("CLAUDE.md", "`src/genesis.gleam:12` says", ["src/genesis.gleam"], False),
                ("CLAUDE.md", "`.claude/skills/x/SKILL.md`.", [], True),
                (skill, "`scripts/session.sh start`", [own], False),
                (skill, "`scripts/session.sh start`", [], True),
                ("CLAUDE.md", "`scripts/session.sh start`", [own], True),
                (".claude/skills/other/SKILL.md", "`scripts/session.sh start`", [own], True)):
            with self.subTest(file=file, cited=cited, tracked=tracked):
                problems = found(file, text_at(4, cited), tracked)
                self.assertEqual(len(problems), 1 if fails else 0, problems)
                if fails:
                    self.assertTrue(problems[0].startswith(file + ":4: "), problems)

    def test_placeholder_and_home_paths_are_skipped_and_a_glob_needs_a_match(self):
        for cited, tracked, fails in (
                ("`.claude/skills/<name>/SKILL.md`", [], False),
                ("`test/<a>_test.gleam test/<b>_test.gleam`", [], False),
                ("`~/.genesis-prime/env.sh`", [], False),
                ("`~/Projects/x/scripts/none.py`", [], False),
                ("`priv/migrations/*.sql`", [], True),
                ("`priv/migrations/*.sql`", ["priv/migrations/0001_a.sql"], False)):
            with self.subTest(cited=cited, tracked=tracked):
                self.assertEqual(len(found("CLAUDE.md", cited, tracked)), 1 if fails else 0)

    def test_a_skill_name_without_a_folder_is_a_problem(self):
        skill = ".claude/skills/running-a-step/SKILL.md"
        agent = "---\nname: zed\nskills:\n  - running-a-step\n  - lost-skill\n---\nBody\n"
        for text, tracked, expected_line in (
                ("the `running-a-step` skill", [], 1),
                ("the running-a-step skill's form", [], 1),
                ("read skills/running-a-step first", [], 1),
                ("the `running-a-step` skill", [skill], None),
                ("the running-a-step skill's form", [skill], None),
                ("read skills/running-a-step first", [skill], None),
                ("a skill or an agent", [], None)):
            with self.subTest(text=text, tracked=tracked):
                problems = found("CLAUDE.md", text, tracked)
                if expected_line is None:
                    self.assertEqual(problems, [])
                else:
                    self.assertEqual(len(problems), 1, problems)
                    self.assertTrue(problems[0].startswith("CLAUDE.md:1: "), problems)
        problems = found(".claude/agents/zed.md", agent, [skill])
        self.assertEqual(len(problems), 1, problems)
        self.assertTrue(problems[0].startswith(".claude/agents/zed.md:5: "), problems)
        self.assertIn("lost-skill", problems[0])

    def test_an_agent_file_whose_name_is_not_its_file_name_is_a_problem(self):
        self.assertEqual(found(".claude/agents/reviewer.md", "---\nname: reviewer\n---\nBody\n"), [])
        problems = found(".claude/agents/reviewer.md", "---\nname: review\n---\nBody\n")
        self.assertEqual(len(problems), 1, problems)
        self.assertTrue(problems[0].startswith(".claude/agents/reviewer.md:2: "), problems)
        self.assertEqual(found("CLAUDE.md", "name: review\n"), [], "only an agent file's name is its file name")

    def test_a_link_a_gleam_module_and_a_script_name_must_exist(self):
        skill = ".claude/skills/a/SKILL.md"
        for file, cited, tracked, fails in (
                (skill, "[b](missing.md)", [], True),
                (skill, "[b](b.md)", [".claude/skills/a/b.md"], False),
                (skill, "[b](b.md#part)", [".claude/skills/a/b.md"], False),
                (skill, "[b](../c/SKILL.md)", [".claude/skills/c/SKILL.md"], False),
                (skill, "[web](https://example.com/x)", [], False),
                ("CLAUDE.md", "`gleam run -m tools/nope -- x`", [], True),
                ("CLAUDE.md", "`gleam run -m tools/there -- x`", ["dev/tools/there.gleam"], False),
                ("CLAUDE.md", "`step_measure.py`", [], True),
                ("CLAUDE.md", "`step_measure.py`", ["scripts/workflow/step_measure.py"], False),
                ("CLAUDE.md", "`client.sh start`", [], True),
                ("CLAUDE.md", "`client.sh start`", [".claude/skills/playing-live/scripts/client.sh"], False),
                ("CLAUDE.md", "in `~/.genesis-prime/env.sh`, and reads env.sh", [], False),
                ("CLAUDE.md", "run `./check fast`", [], True),
                ("CLAUDE.md", "run `./check fast`", ["check"], False),
                ("CLAUDE.md", "run `./setup-check`", [], True),
                ("CLAUDE.md", "run setup-check", ["setup-check"], False)):
            with self.subTest(file=file, cited=cited, tracked=tracked):
                problems = found(file, text_at(7, cited), tracked)
                self.assertEqual(len(problems), 1 if fails else 0, problems)
                if fails:
                    self.assertTrue(problems[0].startswith(file + ":7: "), problems)


def planted_gh(folder: Path) -> Path:
    bin_folder = folder / "bin"
    bin_folder.mkdir()
    plant = bin_folder / "gh"
    plant.write_text(GH_PLANT % {"python": sys.executable})
    plant.chmod(0o755)
    (folder / "plant").mkdir()
    return bin_folder


def command(folder: Path, repo: Path, **plant: str) -> subprocess.CompletedProcess:
    environment = {"PATH": "%s:%s" % (folder / "bin", os.environ["PATH"]), "PLANT_DIR": str(folder / "plant"),
                   "HOME": str(folder), "GIT_CONFIG_GLOBAL": "/dev/null"}
    environment.update(plant)
    return subprocess.run([sys.executable, "-I", str(SCRIPT)], cwd=repo, capture_output=True, text=True, env=environment)


def calls(folder: Path) -> list[str]:
    path = folder / "plant" / "calls"
    return path.read_text().splitlines() if path.exists() else []


def repo_with(folder: Path, files: dict[str, str], name: str = "repo") -> Path:
    repo = folder / name
    for path, text in files.items():
        (repo / path).parent.mkdir(parents=True, exist_ok=True)
        (repo / path).write_text(text)
    subprocess.run(["git", "init", "-q"], cwd=repo, check=True)
    subprocess.run(["git", "add", "-A"], cwd=repo, check=True)
    return repo


class CommandTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.folder = Path(self.temporary.name)
        planted_gh(self.folder)

    def test_one_gh_call_answers_every_number_and_a_failure_fails(self):
        repo = repo_with(self.folder, {"CLAUDE.md": "a #5 and #7\nagain issue 5, open #9\n"})
        done = command(self.folder, repo, PLANT_STATES="5=CLOSED,7=OPEN,9=OPEN")
        self.assertEqual((done.returncode, done.stdout), (0, ""), done.stderr)
        sent = calls(self.folder)
        self.assertEqual(len(sent), 1, sent)
        for number in ("5", "7", "9"):
            self.assertEqual(len(re.findall(r"number: ?%s\b" % number, sent[0])), 1, sent[0])
        # A first failure is tried once more.
        (self.folder / "plant" / "calls").unlink()
        done = command(self.folder, repo, PLANT_STATES="5=CLOSED,7=OPEN,9=OPEN", PLANT_FAIL_CALLS="1")
        self.assertEqual((done.returncode, done.stdout), (0, ""), done.stderr)
        self.assertEqual(len(calls(self.folder)), 2)
        # A second failure fails with gh's message, and never passes.
        (self.folder / "plant" / "calls").unlink()
        done = command(self.folder, repo, PLANT_STATES="5=CLOSED,7=OPEN,9=OPEN", PLANT_FAIL_CALLS="2")
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("plant boom", done.stderr)
        self.assertEqual(len(calls(self.folder)), 2)
        # An empty answer fails too.
        (self.folder / "plant" / "calls").unlink()
        done = command(self.folder, repo, PLANT_EMPTY="1")
        self.assertNotEqual(done.returncode, 0)
        self.assertNotEqual(done.stderr, "")
        # A number gh cannot find (exit status 1 with a NOT_FOUND error) is a problem, not a failed call.
        (self.folder / "plant" / "calls").unlink()
        done = command(self.folder, repo, PLANT_STATES="5=CLOSED,9=OPEN")
        self.assertEqual(done.returncode, 1, done.stderr)
        self.assertTrue(done.stdout.startswith("CLAUDE.md:1: "), done.stdout)
        self.assertEqual(len(calls(self.folder)), 1, "a missing number is not retried")

    def test_the_command_prints_every_planted_case_with_file_and_line_and_exits_one(self):
        repo = repo_with(self.folder, {
            "CLAUDE.md": "\n".join([
                "# Planted",
                "an issue #404 that is not there",
                "work to do: open #5",
                "a script `scripts/nope.py`",
                "a name `nowhere.sh`",
                "a [link](gone.md)",
                "a `gleam run -m tools/gone` module",
                "the lost-thing skill",
                "the `./check` command",
                "a glob `priv/none/*.sql`",
                "a fine one: `scripts/here.py`",
                ""]),
            "scripts/here.py": "",
            ".claude/agents/zed.md": "---\nname: other\nskills:\n  - missing-skill\n---\nBody\n"})
        done = command(self.folder, repo, PLANT_STATES="5=CLOSED")
        self.assertEqual(done.returncode, 1, done.stderr)
        lines = done.stdout.splitlines()
        for where in ("CLAUDE.md:2: ", "CLAUDE.md:3: ", "CLAUDE.md:4: ", "CLAUDE.md:5: ", "CLAUDE.md:6: ",
                      "CLAUDE.md:7: ", "CLAUDE.md:8: ", "CLAUDE.md:9: ", "CLAUDE.md:10: ",
                      ".claude/agents/zed.md:2: ", ".claude/agents/zed.md:4: "):
            self.assertEqual(len([line for line in lines if line.startswith(where)]), 1, (where, done.stdout))
        self.assertEqual(len(lines), 11, done.stdout)
        clean = repo_with(self.folder, {"CLAUDE.md": "Nothing is cited here.\n"}, "clean")
        done = command(self.folder, clean)
        self.assertEqual((done.returncode, done.stdout), (0, ""), done.stderr)


class RealFilesTest(unittest.TestCase):
    def test_the_real_files_have_no_broken_offline_citation(self):
        tracked = subprocess.run(["git", "ls-files"], cwd=REPOSITORY, capture_output=True, text=True, check=True).stdout.splitlines()
        cited = cited_things.scan(REPOSITORY, tracked)
        self.assertGreater(len(cited), 50, "the guidance cites many paths; a scan that finds none is broken")
        self.assertEqual(cited_things.problems(cited, set(tracked), None), [])


if __name__ == "__main__":
    unittest.main()
