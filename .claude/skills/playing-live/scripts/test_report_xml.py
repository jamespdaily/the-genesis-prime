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
ANSWERS = "0x1230x0000013"
PROFILE = {"strName": "Sitting Botter", "nRaceId": 1, "nClassId": 3, "nFactionId": 167, "nLevel": 50, "nGender": 1}


def entry(key, kind, value, indent="    "):
    """One <N> of a table's entries; a table's value is the entries inside it."""
    if kind == "t":
        return f'{indent}<N K="{key}" T="t">\n{value}\n{indent}</N>' if value else f'{indent}<N K="{key}" T="t"/>'
    shown = {True: "+", False: "-"}.get(value, value) if kind == "b" else value
    return f'{indent}<N K="{key}" T="{kind}" V="{shown}"/>'


def sweep_xml(answers=ANSWERS, last_id=None, reported_at=STARTED + 60, profile=PROFILE):
    """The XML the client wrote for GenesisEquip's finished sweep, as the first recorded sitting's file
    holds it: the XML declaration, one entry per line, the entries in the client's own order."""
    last_id = len(ANSWERS) if last_id is None else last_id
    facts = "\n".join(
        entry(key, "s" if isinstance(value, str) else "n", value, indent="        ")
        for key, value in profile.items()
    )
    entries = [
        entry("nFirstId", "n", 1),
        entry("strAnswers", "s", answers),
        entry("bSweep", "b", True),
        entry("tProfile", "t", facts),
        entry("nInstalledAt", "n", STARTED - 100),
        entry("nLastId", "n", last_id),
        entry("nReportedAt", "n", reported_at),
        entry("bReported", "b", True),
    ]
    return '<?xml version="1.0" encoding="UTF-8"?>\n<Document>\n' + "\n".join(entries) + "\n</Document>\n"


def run_equip(xml):
    """report_xml's --equip mode on the XML text, with the client started at STARTED: (status, stdout, stderr)."""
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "GenesisEquip_0_Acct.xml")
        with open(path, "w", encoding="utf-8") as saved:
            saved.write(xml)
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = report_xml.main(["report_xml.py", "--equip", path, str(STARTED)])
    return status, out.getvalue(), err.getvalue()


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
        self.assertEqual(report_xml.convert_equip(sweep_xml()), expected)
        status, out, err = run_equip(sweep_xml())
        self.assertEqual((status, err), (0, ""))
        self.assertEqual(json.loads(out), expected)

    def test_report_xml_refuses_a_sweep_string_whose_length_differs_from_the_id_range(self):
        for answers in (ANSWERS[:-1], ANSWERS + "0", ""):
            with self.subTest(length=len(answers)):
                with self.assertRaisesRegex(ValueError, rf"{len(answers)} .*{len(ANSWERS)}"):
                    report_xml.convert_equip(sweep_xml(answers=answers))
                status, out, err = run_equip(sweep_xml(answers=answers))
                self.assertEqual((status, out), (1, ""))
                self.assertIn("strAnswers", err)

    def test_report_xml_refuses_a_sweep_string_with_a_character_outside_0_to_3_and_x(self):
        for bad in ("4", "X", " ", "-", "a"):
            answers = ANSWERS[:-1] + bad
            with self.subTest(character=bad):
                with self.assertRaisesRegex(ValueError, "character"):
                    report_xml.convert_equip(sweep_xml(answers=answers))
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
        with self.assertRaisesRegex(ValueError, "before the client started"):
            report_xml.check_equip(report_xml.convert_equip(sweep_xml(reported_at=STARTED - 1)), STARTED)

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


if __name__ == "__main__":
    unittest.main()
