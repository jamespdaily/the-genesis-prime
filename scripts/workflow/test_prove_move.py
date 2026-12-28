"""Tests of prove_move.py, the proof that a commit only moved code between modules.

Run: python3 -I scripts/workflow/test_prove_move.py
"""

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import move_project as project  # noqa: E402
import prove_move  # noqa: E402

# The project's two source files moved by hand and formatted: the rule keeps the router, and each
# importer names the new modules.
MOVED = {
    project.RULE: """//// The character's rules.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/greet/greet_step

/// Routes.
pub fn step(state: State, total: Int) -> List(Out) {
  case total > 0 {
    True -> greet_step.greet(state, total)
    False -> []
  }
}
""",
    project.OUT: """/// What a step asks.
pub type Out {
  Send(text: String)
}
""",
    project.GREET: """import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out, Send}
import genesis_prime/character/mail
import gleam/int
import gleam/list

const greeting = "hello  there"

fn tally(greet: Int) -> Int {
  let step = greet - 1
  case step {
    greeting -> greeting
  }
}

/// Greets.
pub fn greet(
  state: State,
  total: Int,
) -> List(Out) {
  // Twice when asked.
  let shout = greeting <> int.to_string(tally(total) * 3)
  list.map([shout, mail.subject(state)], Send)
}
""",
    project.QUALIFIED: """import genesis_prime/character/character_out

pub fn a_line_is_read_test() {
  let out: character_out.Out = character_out.Send("x")
  case out {
    character_out.Send(text) -> text
  }
}
""",
    project.UNQUALIFIED: """import genesis_prime/character/character_out.{type Out, Send}
import genesis_prime/character/character_rule

pub fn a_step_answers_test() {
  let out: Out = Send("x")
  character_rule.step(out, 1)
}
""",
}


def changed(path, old, new):
    assert old in MOVED[path], (path, old)
    return {**MOVED, path: MOVED[path].replace(old, new, 1)}


class ProveMove(unittest.TestCase):
    def prove(self, files):
        with tempfile.TemporaryDirectory() as root:
            before = project.project(root)
            project.write(root, files)
            after = project.commit(root, "move")
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                status = prove_move.main([before, after, root])
            return status, out.getvalue()

    def test_prove_move_passes_a_function_moved_unchanged(self):
        status, out = self.prove(MOVED)
        self.assertEqual(status, 0, out)
        self.assertIn("5 items and 2 importers checked, 0 differences", out)

    def test_prove_move_names_each_difference(self):
        greet, rule = project.GREET, project.RULE
        rows = [
            ("an operator", changed(greet, "* 3", "+ 3"), "greet differs"),
            ("a number", changed(greet, "* 3", "* 4"), "greet differs"),
            ("a string", changed(greet, "hello  there", "hallo  there"), "greeting differs"),
            ("a comment", changed(greet, "Twice", "Once"), "greet differs"),
            (
                "a string's spaces",
                changed(greet, "hello  there", "hello there"),
                "greeting differs",
            ),
            (
                "a function missing",
                changed(greet, "const greeting = \"hello  there\"\n", ""),
                "greeting is in 0 files",
            ),
            (
                "a function in two files",
                {**MOVED, rule: MOVED[rule] + '\nconst greeting = "hello  there"\n'},
                "greeting is in 2 files",
            ),
            (
                "a new function",
                {**MOVED, rule: MOVED[rule] + "\nfn extra() {\n  1\n}\n"},
                "extra is new",
            ),
            (
                "a qualifier that is no new module",
                changed(greet, "tally(total)", "mail.tally(total)"),
                "greet differs",
            ),
            (
                "a qualifier before a local name",
                changed(greet, "greet - 1", "greet_step.greet - 1"),
                "tally differs",
            ),
            (
                "an imported name from another module",
                changed(greet, "import gleam/list", "import other/list"),
                "greet differs",
            ),
            (
                "an importer's expected value",
                changed(project.UNQUALIFIED, "out, 1)", "out, 2)"),
                f"{project.UNQUALIFIED} differs",
            ),
            (
                "an importer's test that is no longer pub",
                changed(project.UNQUALIFIED, "pub fn a_step", "fn a_step"),
                f"{project.UNQUALIFIED} differs",
            ),
            (
                "a subtraction that became a negative number on the next line",
                changed(greet, "greet - 1", "greet\n  -1"),
                "tally differs",
            ),
            (
                "an importer's new import",
                changed(project.UNQUALIFIED, "import", "import gleam/io\nimport"),
                "gleam/io",
            ),
        ]
        for case, files, expected in rows:
            with self.subTest(case):
                status, out = self.prove(files)
                self.assertEqual(status, 1, out)
                self.assertIn(expected, out)


if __name__ == "__main__":
    unittest.main()
