"""Tests of move_functions.py, which moves the character's functions out of its rule file by a
rows file, and of the recipe for a branch that is open while the move lands.

Run: python3 -I scripts/workflow/test_move_functions.py
"""

import contextlib
import io
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import move_functions  # noqa: E402
import move_project as project  # noqa: E402
import prove_move  # noqa: E402

# CI's tools job runs these tests with no Gleam: what each test asserts holds without the formatter.
FORMAT = move_functions.gleam_format if shutil.which("gleam") else lambda text: text


def move(root):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        status = move_functions.main([str(Path(root) / project.ROWS), str(root)], FORMAT)
    return status, out.getvalue()


class MoveFunctions(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.base = project.project(self.root)

    def read(self, path):
        return (self.root / path).read_text()

    def test_move_functions_qualifies_calls_and_not_locals(self):
        status, out = move(self.root)
        self.assertEqual(status, 0, out)
        rule, greet = self.read(project.RULE), self.read(project.GREET)
        self.assertIn("True -> greet_step.greet(state, total)", rule)
        self.assertIn("let step = greet - 1", greet)
        self.assertIn("greeting -> greeting", greet)
        self.assertIn("pub fn greet(", greet)
        self.assertIn("\nfn tally(", greet)
        self.assertIn('const greeting = "hello  there"', greet)
        self.assertIn("pub type Out", self.read(project.OUT))
        self.assertNotIn("import gleam/list", rule)
        self.assertNotIn("----", rule)
        self.assertIn("// ---- the types ----", out)

    def test_move_functions_renames_a_module_whose_name_a_local_has(self):
        source = project.SOURCE.replace(
            "pub fn step(state: State, total: Int) -> List(Out) {\n",
            "pub fn step(state: State, total: Int) -> List(Out) {\n  let greet_step = total\n",
        ).replace("case total > 0 {", "case greet_step > 0 {")
        project.write(self.root, {project.RULE: source})
        status, out = move(self.root)
        self.assertEqual(status, 0, out)
        rule = self.read(project.RULE)
        self.assertIn("import genesis_prime/character/greet/greet_step as greet_step_module", rule)
        self.assertIn("True -> greet_step_module.greet(state, total)", rule)
        self.assertIn("case greet_step > 0 {", rule)

    def test_move_functions_refuses_a_name_with_no_row(self):
        kept = [n for n in project.ROW_LINES if n != "tally"]
        cycle = {**project.ROW_LINES, "tally": "character_rule\tfn\ttally\t6"}
        rows = [
            (
                "a name with no row",
                project.rows(kept),
                ["no row: fn tally", "called from greet/greet_step", "can take it:"],
            ),
            (
                "a row whose name is gone",
                project.rows(more=["greet/greet_step\tfn\tgone\t1"]),
                ["no such fn: gone"],
            ),
            (
                "a cycle",
                project.HEADER + "\n".join(cycle.values()) + "\n",
                [
                    "cycle: character_rule -> greet/greet_step: step reads greet",
                    "cycle: greet/greet_step -> character_rule: greet reads tally",
                ],
            ),
        ]
        for case, text, expected in rows:
            with self.subTest(case):
                project.write(self.root, {project.ROWS: text})
                before = project.snapshot(self.root)
                status, out = move(self.root)
                self.assertEqual(status, 2, out)
                for line in expected:
                    self.assertIn(line, out)
                self.assertEqual(project.snapshot(self.root), before)

    def test_move_functions_rewrites_importers(self):
        status, out = move(self.root)
        self.assertEqual(status, 0, out)
        qualified = self.read(project.QUALIFIED)
        self.assertIn('let out: character_out.Out = character_out.Send("x")', qualified)
        self.assertIn("character_out.Send(text) -> text", qualified)
        self.assertNotIn("character_rule", qualified)
        unqualified = self.read(project.UNQUALIFIED)
        self.assertIn("import genesis_prime/character/character_out.{type Out, Send}", unqualified)
        self.assertIn("import genesis_prime/character/character_rule\n", unqualified)
        self.assertIn('let out: Out = Send("x")', unqualified)

    def test_a_branch_open_during_the_move_keeps_its_change(self):
        branch_edit = ("tally(total) * 3", "tally(total) * 5")
        cases = [
            ("the move alone", None, None),
            ("main changes a router function", None, (project.RULE, "total > 0", "total > 7")),
            (
                "a hand edit in the function the branch changed",
                (project.GREET, "/// Greets.", "/// Greets, politely."),
                None,
            ),
            (
                "a hand edit in the line the branch changed",
                (project.GREET, "tally(total) * 3", "tally(total) * 4"),
                None,
            ),
        ]
        for case, hand_edit, router_change in cases:
            with self.subTest(case), tempfile.TemporaryDirectory() as folder:
                self.recipe(Path(folder), case, branch_edit, hand_edit, router_change)

    def recipe(self, root, case, branch_edit, hand_edit, router_change):
        def replace(path, old, new):
            text = (root / path).read_text()
            self.assertIn(old, text, (case, path))
            (root / path).write_text(text.replace(old, new, 1))

        project.project(root)
        # The branch: an edit inside a function that moves, and a new function it calls.
        project.git(root, "checkout", "-qb", "branch")
        replace(project.RULE, *branch_edit)
        replace(project.RULE, "mail.subject(state)", "wave(state)")
        with (root / project.RULE).open("a") as rule:
            rule.write("\nfn wave(state: State) -> String {\n  mail.subject(state)\n}\n")
        project.commit(root, "the branch's work")
        # Main: T holds the tool and the rows, M the move's output alone, then the hand edits.
        project.git(root, "checkout", "-q", "main")
        project.write(root, {"scripts/workflow/move_note": "part 1\n"})
        part_1 = project.commit(root, "T")
        self.assertEqual(move(root)[0], 0, case)
        part_2 = project.commit(root, "M")
        if hand_edit:
            replace(*hand_edit)
            project.commit(root, "part 3")
        if router_change:
            replace(*router_change)
            project.commit(root, "main goes on")
        # The recipe.
        project.git(root, "checkout", "-q", "branch")
        project.git(root, "merge", "-q", "--no-edit", part_1)
        wave = "greet/greet_step\tfn\twave\t3\n"
        (root / project.ROWS).write_text((root / project.ROWS).read_text() + wave)
        status, out = move(root)
        self.assertEqual(status, 0, (case, out))
        moved = project.commit(root, "the branch's move")
        proof = io.StringIO()
        with contextlib.redirect_stdout(proof):
            status = prove_move.main([f"{moved}~1", moved, str(root)])
        self.assertEqual(status, 0, (case, proof.getvalue()))
        project.git(root, "merge", "-q", "--no-edit", "-s", "ours", part_2)
        merged = project.git(root, "merge", "--no-edit", "main", check=False)
        if case == "a hand edit in the line the branch changed":
            self.assertNotEqual(merged.returncode, 0, merged.stdout)
            self.assertIn("CONFLICT", merged.stdout)
            return
        self.assertEqual(merged.returncode, 0, (case, merged.stdout, merged.stderr))
        greet = (root / project.GREET).read_text()
        self.assertIn("tally(total) * 5", greet, case)
        self.assertIn("fn wave(", greet, case)
        self.assertIn("wave(state)", greet, case)
        if hand_edit:
            self.assertIn("/// Greets, politely.", greet, case)
        if router_change:
            self.assertIn("total > 7", (root / project.RULE).read_text(), case)


if __name__ == "__main__":
    unittest.main()
