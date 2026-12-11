"""Tests of report_xml.py: the conversion of GenesisEquip's sweep save and the one acceptance collect makes of
every kind of save (snapshot, timeline, equip).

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
        entry("nItem2Build", "n", 16042),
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


def table_xml(table, indent="    "):
    """The <N> entries of a Python table (dict keys are K, list positions F), as the client writes them."""
    items = table.items() if isinstance(table, dict) else enumerate(table, start=1)
    lines = []
    for key, value in items:
        shown = f'K="{key}"' if isinstance(table, dict) else f'F="{key}"'
        if isinstance(value, (dict, list)):
            lines.append(f'{indent}<N {shown} T="t">\n{table_xml(value, indent + "    ")}\n{indent}</N>')
        elif isinstance(value, bool):
            lines.append(f'{indent}<N {shown} T="b" V="{"+" if value else "-"}"/>')
        else:
            lines.append(f'{indent}<N {shown} T="{"s" if isinstance(value, str) else "n"}" V="{value}"/>')
    return "\n".join(lines)


def document(table):
    """The XML of a saved table: a <Document> holding its entries."""
    return '<?xml version="1.0" encoding="UTF-8"?>\n<Document>\n' + table_xml(table) + "\n</Document>\n"


def run_save(kind, xml, **values):
    """report_xml's --save mode for the kind on the XML text, with the values it is given (started_unix=,
    installed_at=): (status, stdout, stderr)."""
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "saved.xml")
        with open(path, "w", encoding="utf-8") as saved:
            saved.write(xml)
        return run_report_xml("--save", kind, path, *(f"{name}={value}" for name, value in values.items()))


def run_equip(xml, installed_at=INSTALLED):
    """The equip kind on the XML text, with the client started at STARTED and the install on the PC at
    installed_at: (status, stdout, stderr)."""
    return run_save("equip", xml, started_unix=STARTED, installed_at=installed_at)


class SweepConversionTest(unittest.TestCase):
    def test_report_xml_converts_a_sweep_save_to_json_with_the_exact_keys(self):
        expected = {
            "bSweep": True,
            "bReported": True,
            "nReportedAt": STARTED + 60,
            "nInstalledAt": STARTED - 100,
            "nItem2Build": 16042,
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
        # The snapshot (GenesisReport's own save) and the sweep pass the same rule, check_saved.
        for report, accepted in (
            ({"bReported": True, "nReportedAt": STARTED}, True),
            ({"bReported": True, "nReportedAt": STARTED - 1}, False),
            ({"bReported": False, "nReportedAt": STARTED + 1}, False),
            ({"nReportedAt": STARTED + 1}, False),
            ({"bReported": True}, False),
        ):
            with self.subTest(report=report):
                status, out, err = run_save("snapshot", document(report), started_unix=STARTED)
                self.assertEqual((status, bool(out)), (0 if accepted else 1, accepted), err)
        status, out, err = run_equip(sweep_xml().replace('K="bReported" T="b" V="+"', 'K="bReported" T="b" V="-"'))
        self.assertEqual((status, out), (1, ""))
        self.assertIn("unfinished", err)

    def test_collect_says_the_sweep_save_is_unfinished_for_the_save_the_addon_writes_before_its_sweep(self):
        # GenesisEquip.lua writes {bSweep = true, bReported = false, nInstalledAt} before the sweep runs; the
        # person reads that the save is unfinished, not which keys it lacks.
        before_sweep = document({"bSweep": True, "bReported": False, "nInstalledAt": INSTALLED})
        status, out, err = run_equip(before_sweep)
        self.assertEqual((status, out), (1, ""))
        self.assertIn("the save is unfinished", err)

    def test_collect_refuses_a_save_asked_for_with_the_wrong_values_for_its_kind(self):
        # Each kind names the values it needs; one missing, extra or unknown is refused (status 2) and no
        # value falls back to 0, so a kind that skipped the client's start never accepts an old save.
        xml = sweep_xml()
        status, out, err = run_save("equip", xml, started_unix=STARTED, installed_at=INSTALLED)
        self.assertEqual((status, err), (0, ""), "the values the equip kind names are accepted")
        for kind, given in (
            ("equip", {"started_unix": STARTED}),
            ("equip", {"installed_at": INSTALLED}),
            ("snapshot", {}),
            ("snapshot", {"started_unix": STARTED, "installed_at": INSTALLED}),
            ("timeline", {"started_unix": STARTED}),
            ("timeline", {}),
            ("report", {"started_unix": STARTED}),
        ):
            with self.subTest(kind=kind, given=sorted(given)):
                status, out, err = run_save(kind, xml, **given)
                self.assertEqual((status, out), (2, ""))
                self.assertIn("usage", err)


class TimelineTest(unittest.TestCase):
    ENTRY = {"nTime": INSTALLED + 10, "nGameTime": 5.5, "strSource": "poll", "bInCombat": False, "nResource": 5, "nMaxResource": 10}

    def timeline(self, **changes):
        report = {
            "bTimeline": True, "bReported": True, "nInstalledAt": INSTALLED, "nReportedAt": INSTALLED + 20,
            "bTimelineFinished": False, "arTimeline": [self.ENTRY],
        }
        return document({**report, **changes})

    def test_report_xml_accepts_a_timeline_of_this_install_and_prints_its_lines(self):
        status, out, err = run_save("timeline", self.timeline(), installed_at=INSTALLED)
        self.assertEqual((status, err), (0, ""))
        report = json.loads(out)
        self.assertEqual(report["arTimeline"], [self.ENTRY])
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "report.json")
            with open(path, "w", encoding="utf-8") as saved:
                saved.write(out)
            status, lines, err = run_report_xml("--lines", path, f"installed_at={INSTALLED}")
        self.assertEqual((status, err), (0, ""))
        first, last = lines.splitlines()
        self.assertTrue(first.endswith("game 5.5 poll combat false resource 5/10"), first)
        self.assertTrue(last.startswith("end saved ") and last.endswith("finished false"), last)

    def test_report_xml_refuses_a_timeline_that_another_install_made_or_that_goes_back_in_time(self):
        status, out, err = run_save("timeline", self.timeline(), installed_at=INSTALLED + 1)
        self.assertEqual((status, out), (1, ""))
        self.assertIn("earlier session", err)
        early = dict(self.ENTRY, nTime=INSTALLED - 1)
        status, out, err = run_save("timeline", self.timeline(arTimeline=[early]), installed_at=INSTALLED)
        self.assertEqual((status, out), (1, ""))
        self.assertIn("before", err)
        status, out, err = run_save("timeline", self.timeline(bReported=False), installed_at=INSTALLED)
        self.assertEqual((status, out), (1, ""))
        self.assertIn("unfinished", err)


if __name__ == "__main__":
    unittest.main()
