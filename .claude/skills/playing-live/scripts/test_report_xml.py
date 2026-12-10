"""Tests of report_xml.py's equip sweep: the conversion of GenesisEquip's save and the checks collect makes.

Run: python3 -I -m unittest discover -s .claude/skills/playing-live/scripts -p 'test_*.py'

The XML is the saved-addon format of fact 0x140185f30 (what report_xml.py's header describes): an <N>
per table entry, K the string key, T the type, V the value. sweep_xml lays its entries out as the client
wrote them in the live sitting that saved a sweep for a level 50 Exile Esper (the XML declaration, one
entry per line, the client's key order), with a short answer string in place of the 93,022 characters.
"""

import contextlib
import io
import json
import os
import tempfile
import unittest

import report_xml

STARTED = 1000
INSTALLED = STARTED - 100
ANSWERS = "0x1230x0000013"
PROFILE = {"strName": "Sitting Botter", "nRaceId": 1, "nClassId": 3, "nFactionId": 167, "nLevel": 50, "nGender": 1}


def entry(key, kind, value, indent="    "):
    """One <N> of a table's entries; a table's value is the entries inside it."""
    if kind == "t":
        return f'{indent}<N K="{key}" T="t">\n{value}\n{indent}</N>' if value else f'{indent}<N K="{key}" T="t"/>'
    shown = {True: "+", False: "-"}.get(value, value) if kind == "b" else value
    return f'{indent}<N K="{key}" T="{kind}" V="{shown}"/>'


def sweep_xml(answers=ANSWERS, reported_at=STARTED + 60, profile=PROFILE):
    """The XML the client wrote for GenesisEquip's finished sweep, as the first recorded sitting's file
    holds it: the XML declaration, one entry per line, the entries in the client's own order."""
    facts = "\n".join(
        entry(key, "s" if isinstance(value, str) else "n", value, indent="        ")
        for key, value in profile.items()
    )
    entries = [
        entry("nFirstId", "n", 1),
        entry("strAnswers", "s", answers),
        entry("bSweep", "b", True),
        entry("tProfile", "t", facts),
        entry("nInstalledAt", "n", INSTALLED),
        entry("nLastId", "n", len(ANSWERS)),
        entry("nReportedAt", "n", reported_at),
        entry("bReported", "b", True),
    ]
    return '<?xml version="1.0" encoding="UTF-8"?>\n<Document>\n' + "\n".join(entries) + "\n</Document>\n"


def run_report_xml(*arguments):
    """report_xml.main with the arguments: (status, stdout, stderr)."""
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        status = report_xml.main(["report_xml.py", *arguments])
    return status, out.getvalue(), err.getvalue()


def run_equip(xml, installed_at=None):
    """report_xml's --equip mode on the XML text, with the client started at STARTED (and the install at
    installed_at when it is given): (status, stdout, stderr)."""
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "GenesisEquip_0_Acct.xml")
        with open(path, "w", encoding="utf-8") as saved:
            saved.write(xml)
        given = [] if installed_at is None else [str(installed_at)]
        return run_report_xml("--equip", path, str(STARTED), *given)


class SweepConversionTest(unittest.TestCase):
    def test_report_xml_converts_a_sweep_save_to_json_with_the_exact_keys(self):
        expected = {
            "bSweep": True,
            "bReported": True,
            "nReportedAt": STARTED + 60,
            "nInstalledAt": STARTED - 100,
            "nFirstId": 1,
            "nLastId": len(ANSWERS),
            "strAnswers": ANSWERS,
            "tProfile": PROFILE,
        }
        status, out, err = run_equip(sweep_xml())
        self.assertEqual((status, err), (0, ""))
        self.assertEqual(json.loads(out), expected)

    def test_report_xml_refuses_a_sweep_string_whose_length_differs_from_the_id_range(self):
        for answers in (ANSWERS[:-1], ANSWERS + "0", ""):
            with self.subTest(length=len(answers)):
                status, out, err = run_equip(sweep_xml(answers=answers))
                self.assertEqual((status, out), (1, ""))
                self.assertRegex(err, rf"strAnswers holds {len(answers)} .*{len(ANSWERS)}")

    def test_report_xml_refuses_a_sweep_string_with_a_character_outside_0_to_3_and_x(self):
        for bad in ("4", "X", " ", "-", "a"):
            answers = ANSWERS[:-1] + bad
            with self.subTest(character=bad):
                status, out, err = run_equip(sweep_xml(answers=answers))
                self.assertEqual((status, out), (1, ""))
                self.assertIn("character", err)


class SweepCollectTest(unittest.TestCase):
    def test_collect_refuses_a_sweep_save_older_than_the_client_start(self):
        status, out, err = run_equip(sweep_xml(reported_at=STARTED))
        self.assertEqual((status, err), (0, ""), "a save made as the client started is accepted")
        status, out, err = run_equip(sweep_xml(reported_at=STARTED - 1))
        self.assertEqual((status, out), (1, ""))
        self.assertIn("before the client started", err)

    def test_collect_refuses_a_sweep_save_with_a_missing_profile_fact(self):
        for missing in PROFILE:
            profile = {key: value for key, value in PROFILE.items() if key != missing}
            with self.subTest(missing=missing):
                status, out, err = run_equip(sweep_xml(profile=profile))
                self.assertEqual((status, out), (1, ""))
                self.assertIn(missing, err)
        status, out, err = run_equip(sweep_xml(profile={}))
        self.assertEqual((status, out), (1, ""))
        self.assertIn("tProfile", err)

    def test_collect_refuses_a_sweep_save_from_another_install_than_the_one_on_the_pc(self):
        status, out, err = run_equip(sweep_xml(), installed_at=INSTALLED)
        self.assertEqual((status, err), (0, ""))
        status, out, err = run_equip(sweep_xml(), installed_at=INSTALLED + 1)
        self.assertEqual((status, out), (1, ""))
        self.assertIn("earlier session", err)

    def test_collect_refuses_a_save_that_is_unfinished_or_older_than_the_client_start_in_every_kind(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "report.json")
            for report, accepted in (
                ({"bReported": True, "nReportedAt": STARTED}, True),
                ({"bReported": True, "nReportedAt": STARTED - 1}, False),
                ({"bReported": False, "nReportedAt": STARTED + 1}, False),
                ({"nReportedAt": STARTED + 1}, False),
                ({"bReported": True}, False),
            ):
                with self.subTest(report=report):
                    with open(path, "w", encoding="utf-8") as saved:
                        json.dump(report, saved)
                    status, out, err = run_report_xml("--accept", path, str(STARTED))
                    self.assertEqual((status, out == ""), (0 if accepted else 1, True), err)


if __name__ == "__main__":
    unittest.main()
