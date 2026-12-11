"""Tests of session_verdict.py's equip mode: the client's equip answers, as GenesisEquip saves them, against
the server's, which tools/equip_string prints.

Run: python3 -I -m unittest discover -s .claude/skills/playing-live/scripts -p 'test_*.py'

The two strings hold one character for each item id from 1: the add-on's "0123x" (the digit is
2 * Item:IsEquippable + Item:CanEquip, x is an id the client has no row for, 0x140416000) and the server's
"0123x?" (? is an id whose prerequisite the server does not read). A report is the add-on's save as
report_xml.py converts it; the server's file is the tool's one line, "<race> <gender> <faction> <class> <level> <digits>".
"""

import contextlib
import io
import json
import os
import re
import tempfile
import unittest
from pathlib import Path

import item2_build
import session_verdict

# The build of the Mac's tables.
BUILD = item2_build.mac_build()
PROFILE = {"nFactionId": 166, "nClassId": 1, "nLevel": 30, "nRaceId": 1, "nGender": 0, "strName": "Grozim Vroc"}
SERVER_PROFILE = "1 0 166 1 30"

# (client, server) of each id from 1, and what the verdict makes of the pair.
PAIRS = [
    ("3", "3"),  # 1 equal
    ("2", "2"),  # 2 equal
    ("0", "0"),  # 3 equal
    ("3", "0"),  # 4 differs: the client calls it equippable and wearable, the server not equippable
    ("2", "3"),  # 5 differs
    ("2", "?"),  # 6 the server did not read it
    ("3", "?"),  # 7 the server did not read it
    ("x", "3"),  # 8 the client has no row
    ("x", "0"),  # 9 the client has no row
    ("x", "x"),  # 10 equal: neither has a row
    ("0", "x"),  # 11 differs: the server has no row, the client has
    ("2", "2"),  # 12 equal
]


def write_folder(folder, pairs, build=BUILD, profile=PROFILE, server_profile=SERVER_PROFILE, client=None):
    """A session folder: the add-on's report.json and the tool's server-equip.txt for the pairs."""
    answers = "".join(c for c, _ in pairs) if client is None else client
    report = {"bSweep": True, "bReported": True, "nFirstId": 1, "nLastId": len(answers), "strAnswers": answers}
    if build is not None:
        report["nItem2Build"] = build
    if profile is not None:
        report["tProfile"] = profile
    Path(folder, "report.json").write_text(json.dumps(report), encoding="utf-8")
    Path(folder, "server-equip.txt").write_text(f"{server_profile} {''.join(s for _, s in pairs)}\n", encoding="utf-8")


def verdict(pairs, **given):
    """session_verdict.py --equip on a folder written for the pairs: (status, output lines)."""
    with tempfile.TemporaryDirectory() as folder:
        write_folder(folder, pairs, **given)
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = session_verdict.main(["session_verdict.py", "--equip", folder])
        return status, out.getvalue().splitlines()


class EquipVerdictTest(unittest.TestCase):
    def test_the_counts_add_up_and_the_diff_lists_the_differing_ids(self):
        status, lines = verdict(PAIRS)
        self.assertIn("ok   the counts add up: 12 ids = 5 equal + 3 differ + 2 server did not read + 2 client has no row", lines)
        differing = [line for line in lines if re.match(r"FAIL id \d+ differs", line)]
        self.assertEqual(
            differing,
            ["FAIL id 4 differs: client 3, server 0", "FAIL id 5 differs: client 2, server 3",
             "FAIL id 11 differs: client 0, server x"],
        )
        self.assertEqual(status, 1)

    def test_a_wrong_length_or_a_missing_profile_fails(self):
        # A client string one character short of the server's.
        status, lines = verdict(PAIRS, client="".join(c for c, _ in PAIRS)[:-1])
        self.assertEqual(status, 1)
        self.assertIn("FAIL the client's string is as long as the server's: client 11, server 12", lines)
        self.assertFalse([line for line in lines if "the counts add up" in line], "no comparison of unequal strings")
        # A report with no profile cannot be matched to the server's character.
        status, lines = verdict([("3", "3")], profile=None)
        self.assertEqual(status, 1)
        self.assertEqual(
            [line for line in lines if line.startswith("FAIL the report holds the profile")],
            ["FAIL the report holds the profile the server's string is for: the report has no tProfile"],
        )
        # A profile of another class, race or gender than the server's string.
        for key, other, client_text in (
            ("nClassId", 2, "race 1, gender 0, faction 166, class 2, level 30"),
            ("nRaceId", 4, "race 4, gender 0, faction 166, class 1, level 30"),
            ("nGender", 1, "race 1, gender 1, faction 166, class 1, level 30"),
        ):
            with self.subTest(key=key):
                status, lines = verdict([("3", "3")], profile=dict(PROFILE, **{key: other}))
                self.assertEqual(status, 1)
                self.assertIn(
                    f"FAIL the report holds the profile the server's string is for: client {client_text}; "
                    "server race 1, gender 0, faction 166, class 1, level 30", lines)

    def test_a_proxy_row_the_client_calls_equippable_fails(self):
        # A proxy row (Item2.flags 0x4000) has slot flags 0 in the server and is not equippable: digit 0.
        # If the client calls it equippable (2 or 3), it is a difference like any other.
        for answer in ("2", "3"):
            with self.subTest(answer=answer):
                status, lines = verdict([("0", "0"), (answer, "0")])
                self.assertEqual(status, 1)
                self.assertIn(f"FAIL id 2 differs: client {answer}, server 0", lines)

    def test_unread_and_client_no_row_ids_do_not_fail(self):
        pairs = [("3", "3"), ("2", "?"), ("x", "3"), ("x", "x"), ("0", "0")]
        status, lines = verdict(pairs)
        self.assertEqual(status, 0, lines)
        self.assertIn("ok   id 2: server did not read: client says 2", lines)
        self.assertIn("ok   id 3: client has no row", lines)
        self.assertIn("ok   the counts add up: 5 ids = 3 equal + 0 differ + 1 server did not read + 1 client has no row", lines)
        self.assertFalse([line for line in lines if line.startswith("FAIL")], lines)

    def test_a_build_mismatch_or_a_missing_build_is_refused(self):
        status, lines = verdict([("3", "3")], build=BUILD - 1)
        self.assertEqual(status, 1)
        self.assertIn(f"FAIL the add-on saved the Mac's Item2 build: client {BUILD - 1}, Mac {BUILD}", lines)
        self.assertFalse([line for line in lines if "the counts add up" in line], "no comparison across builds")
        status, lines = verdict([("3", "3")], build=None)
        self.assertEqual(status, 1)
        self.assertIn(f"FAIL the add-on saved the Mac's Item2 build: the report has no nItem2Build; Mac {BUILD}", lines)
        self.assertFalse([line for line in lines if "the counts add up" in line], "no comparison without a build")

    def test_a_difference_exits_1_and_prints_the_ids(self):
        status, lines = verdict(PAIRS)
        self.assertEqual(status, 1)
        # Each line is a check of the verdict and each id is a number: the output names no item.
        known = [r"(ok  |FAIL) (the [A-Za-z0-9' -]+|id \d+( differs)?): .*"]
        for line in lines:
            with self.subTest(line=line):
                self.assertTrue(any(re.fullmatch(pattern, line) for pattern in known), line)
        differing = [line for line in lines if " differs" in line]
        self.assertEqual(len(differing), 3)
        for line in differing:
            self.assertRegex(line, r"FAIL id \d+ differs: client [0-3x?], server [0-3x?]")


if __name__ == "__main__":
    unittest.main()
