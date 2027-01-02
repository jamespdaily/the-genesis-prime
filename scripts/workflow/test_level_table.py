"""scripts/workflow/level_table.py: the drop rule and the table on planted figures, and the command on
a planted run in place of `tools/route_world`.

The command runs in a folder of the test's own: a git repository with one commit, a kept file, a
results folder and a plan. The planted run takes the same arguments as `tools/route_world`, reads
from the plan what to do for its run and GENESIS_TEST_SEED_SALT, and notes its start and end in
`calls`. A plan's step is `{"line": TEXT}` (write that result line), `{"status": N}` (end with it,
writing nothing), `{"hang": true}` (write half a line and wait to be stopped) or, beside a line,
`{"together": N}` (end only once N runs have started).

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_level_table.py'
"""

import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import level_table  # noqa: E402

SCRIPT = Path(__file__).resolve().parent / "level_table.py"

PLANTED = r'''
import json, os, sys, time
folder = os.path.dirname(os.path.abspath(__file__))
args = sys.argv[1:]
named = {args[at]: args[at + 1] for at in range(0, len(args), 2)}
run = named["--creation"] + "_" + named.get("--level", "new")
salt = os.environ.get("GENESIS_TEST_SEED_SALT", "")

def note(what):
    with open(os.path.join(folder, "calls"), "a") as calls:
        calls.write(json.dumps({"what": what, "run": run, "salt": salt, "args": args}) + "\n")

def starts():
    with open(os.path.join(folder, "calls")) as calls:
        return sum(1 for row in calls if json.loads(row)["what"] == "start")

with open(os.path.join(folder, "plan.json")) as text:
    plan = json.load(text)
steps = plan[run]
with_salt = steps.get(salt, steps.get("*"))
note("start")
if with_salt.get("hang"):
    with open(named["--result"], "w") as result:
        result.write("half a li")
    note("hanging")
    time.sleep(30)
    sys.exit(9)
if "together" in with_salt:
    deadline = time.monotonic() + 20
    while starts() < with_salt["together"] and time.monotonic() < deadline:
        time.sleep(0.01)
    time.sleep(0.1)
note("end")
if "line" in with_salt:
    with open(named["--result"], "w") as result:
        result.write(with_salt["line"] + "\n")
sys.exit(with_salt.get("status", 0))
'''

FLOORS = level_table.level_floors()


def line(level: str, done: str = "no", xp_short: int = 400_000, unaided: str = "-") -> str:
    """The result line `tools/route_world` writes (`bots/route_bot/report.result_line`)."""
    return "\t".join([unaided, level, done, str(xp_short), "37", "2", "38", "124", "the bound of 300 minutes"])


def figures(level: int, done: bool = False, xp_short: int = 400_000) -> level_table.Figures:
    return level_table.Figures(
        level=level,
        done=done,
        xp_short=xp_short,
        quests=37,
        deaths=2,
        kill_share=38,
        minutes=124,
        commit="aaaaaaaaaaaa",
        stop="the bound of 300 minutes",
    )


def kept_line(character: str, creation: int, start: str, zone: str, held: level_table.Figures | None) -> str:
    return level_table.written(level_table.Run(character, creation, start, zone, held))


class TheRuleTest(unittest.TestCase):
    def test_a_run_is_short_past_half_a_level_or_when_a_done_stretch_is_not_done(self):
        cases = [
            ("a line not played", None, figures(100), False),
            ("half a level below", figures(4985), figures(4935), False),
            ("more than half a level below", figures(4985), figures(4934), True),
            ("above", figures(4985), figures(4999), False),
            ("done and not done again", figures(2200, done=True), figures(2199), True),
            ("done and done again", figures(2200, done=True), figures(2200, done=True), False),
            ("done where the line is not", figures(4985), figures(2200, done=True), False),
        ]
        for reason, kept, new, short in cases:
            with self.subTest(reason):
                self.assertEqual(level_table.is_short(kept, new), short)

    def test_the_table_shows_each_character_on_one_line_with_the_xp_still_to_prove(self):
        # The stretches of each side start at the same levels (`route_bot.legs`). XpPerLevel rows
        # 6, 14, 22, 46 and 50 give what an unplayed stretch and a stretch short of its end lack.
        runs = []
        for character, creation, new, played in [
            ("Medic Exile", 477, figures(1110), {"46": figures(4985, xp_short=385_686)}),
            (
                "Medic Dominion",
                489,
                None,
                {"14": figures(2200, done=True), "46": figures(4902, xp_short=2_447_084)},
            ),
        ]:
            runs.append(level_table.Run(character, creation, "new", "-", new))
            for start in ["6", "14", "22", "28", "34", "40", "46"]:
                runs.append(level_table.Run(character, creation, start, "1", played.get(start)))
        self.assertEqual(
            level_table.table(runs, FLOORS)[:4],
            [
                "                  no stand-in | made ready at the level (a stand-in)                 | XP still",
                "                  from new    | 6      14     22     28     34     40     46         | to prove",
                "Medic Exile       11.1        | ·      ·      ·      ·      ·      ·      49.8       | 17,867,076",
                "Medic Dominion    ·           | ·      done   ·      ·      ·      ·      49.0       | 19,484,224",
            ],
        )


class TheCommandTest(unittest.TestCase):
    def setUp(self):
        held = tempfile.TemporaryDirectory()
        self.addCleanup(held.cleanup)
        self.folder = Path(held.name)
        self.repo = self.folder / "repo"
        self.repo.mkdir()
        (self.repo / "tracked").write_text("one\n")
        for args in (["init", "-q"], ["add", "tracked"], ["commit", "-q", "-m", "one"]):
            subprocess.run(
                ["git", "-c", "user.name=a", "-c", "user.email=a@a", "-C", str(self.repo), *args], check=True
            )
        (self.folder / "planted.py").write_text(PLANTED)
        self.kept = self.folder / "kept.tsv"
        self.env = {
            "PATH": os.environ["PATH"],
            "HOME": str(self.folder),
            "GENESIS_WORLD_DATA": str(self.folder),
            "GENESIS_JABBITHOLE_DIR": str(self.folder),
        }

    def plant(self, plan: dict, kept: list[str]):
        (self.folder / "plan.json").write_text(json.dumps(plan))
        self.kept.write_text("".join(row + "\n" for row in kept))

    def command(self, *args: str) -> list[str]:
        return [
            sys.executable,
            "-I",
            str(SCRIPT),
            "--repo",
            str(self.repo),
            "--kept",
            str(self.kept),
            "--results",
            str(self.folder / "results"),
            "--command",
            f"{sys.executable} -I {self.folder / 'planted.py'}",
            *args,
        ]

    def play(self, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run(self.command(*args), env=self.env, capture_output=True, text=True, timeout=30)

    def calls(self, what: str = "start") -> list[dict]:
        path = self.folder / "calls"
        rows = [json.loads(row) for row in path.read_text().splitlines()] if path.exists() else []
        return [row for row in rows if row["what"] == what]

    def test_a_drop_is_two_short_runs_and_the_second_has_other_dice(self):
        self.plant(
            {"477_46": {"*": {"line": line("48.10")}}},
            [kept_line("Medic Exile", 477, "46", "2033", figures(4985))],
        )
        dropped = self.play()
        self.assertEqual(dropped.returncode, 1, dropped.stdout + dropped.stderr)
        self.assertIn("48.1 was 49.8 DROP", dropped.stdout)
        self.assertEqual([call["salt"] for call in self.calls()], ["", "again"])

        self.plant(
            {"477_40": {"": {"line": line("44.00")}, "again": {"line": line("45.90")}}},
            [kept_line("Medic Exile", 477, "40", "377", figures(4600))],
        )
        passed = self.play()
        self.assertEqual(passed.returncode, 0, passed.stdout + passed.stderr)
        self.assertNotIn("DROP", passed.stdout)
        self.assertIn("45.9", passed.stdout)

    def test_a_second_start_plays_only_what_has_no_result(self):
        kept = [
            kept_line("Medic Exile", 477, "new", "-", None),
            kept_line("Medic Exile", 477, "46", "2033", None),
        ]
        self.plant(
            {"477_new": {"*": {"line": line("12.00", unaided="11.10")}}, "477_46": {"*": {"hang": True}}},
            kept,
        )
        first = subprocess.Popen(self.command(), env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(first.kill)
        deadline = time.monotonic() + 10
        # The first start is stopped once one run has ended and the other is half written.
        while not (self.calls("hanging") and list(self.folder.glob("results/*/477_new.tsv"))):
            self.assertIsNone(first.poll(), "the first start ended before it was stopped")
            self.assertLess(time.monotonic(), deadline, "the first start never reached its two states")
            time.sleep(0.01)
        first.send_signal(signal.SIGTERM)
        first.wait(timeout=10)

        self.plant(
            {"477_new": {"*": {"status": 9}}, "477_46": {"*": {"line": line("49.85", "no", 385_686)}}}, kept
        )
        (self.folder / "calls").unlink()
        second = self.play()
        self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
        self.assertEqual([call["run"] for call in self.calls()], ["477_46"])
        self.assertIn("11.1", second.stdout)
        self.assertIn("49.8", second.stdout)

    def test_a_run_with_no_result_ends_with_2_and_is_not_a_drop(self):
        self.plant(
            {"477_46": {"*": {"status": 1}}, "477_new": {"*": {"status": 0}}},
            [
                kept_line("Medic Exile", 477, "new", "-", figures(1110)),
                kept_line("Medic Exile", 477, "46", "2033", figures(4985)),
            ],
        )
        ran = self.play()
        self.assertEqual(ran.returncode, 2, ran.stdout + ran.stderr)
        self.assertNotIn("DROP", ran.stdout)
        self.assertIn("Medic Exile from 46: no result", ran.stdout)
        self.assertIn("Medic Exile from new: no result", ran.stdout)

    def test_at_most_two_runs_go_at_once(self):
        starts = ["14", "22", "28", "34"]
        self.plant(
            {f"477_{start}": {"*": {"line": line("45.00"), "together": 2}} for start in starts},
            [kept_line("Medic Exile", 477, start, "1", None) for start in starts],
        )
        ran = self.play()
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        going, most = 0, 0
        for row in (self.folder / "calls").read_text().splitlines():
            going += 1 if json.loads(row)["what"] == "start" else -1
            most = max(most, going)
        self.assertEqual(most, 2)
        self.assertEqual(len(self.calls()), 4)

    def test_keep_raises_a_line_and_never_lowers_one(self):
        kept = [
            kept_line("Medic Exile", 477, "new", "-", None),
            kept_line("Medic Exile", 477, "40", "377", figures(4500)),
            kept_line("Medic Exile", 477, "46", "2033", figures(4985)),
            kept_line("Medic Exile", 477, "34", "1402", figures(4000, done=True)),
        ]
        self.plant(
            {
                "477_new": {"*": {"line": line("12.00", unaided="11.10")}},
                "477_40": {"*": {"line": line("45.50")}},
                "477_46": {"*": {"line": line("49.60")}},
                "477_34": {"*": {"line": line("39.90")}},
            },
            kept,
        )
        ran = self.play("--keep")
        self.assertEqual(ran.returncode, 1, ran.stdout + ran.stderr)
        held = {row.split("\t")[2]: row.split("\t") for row in self.kept.read_text().splitlines()}
        self.assertEqual(list(held), ["new", "40", "46", "34"])
        self.assertEqual(held["new"][4:6], ["11.10", "no"])
        self.assertEqual(held["40"][4], "45.50")
        self.assertEqual(held["46"], kept[2].split("\t"))
        self.assertEqual(held["34"], kept[3].split("\t"))


if __name__ == "__main__":
    unittest.main()
