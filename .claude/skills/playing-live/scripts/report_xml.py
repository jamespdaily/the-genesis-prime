"""Converts the XML the client saves for an addon (AddonSaveData\\<addon>_<n>_<level>.xml) to JSON, and accepts it.

    python3 -I report_xml.py <file.xml>
    python3 -I report_xml.py --save <kind> <file.xml> [started_unix=<n>] [installed_at=<n>]
    python3 -I report_xml.py --lines <report.json> installed_at=<n>

The first form's JSON goes to standard output. The format is the one SaveAddonObject writes (fact 0x140185f30):
a <Document> holding one <N> per table entry; K="key" gives a string key and F="n" a number key;
T is the value's type (t table, n number, s string, b boolean); V is the value (a boolean is + or
-, text is XML-escaped); a table's entries are its own <N> children; an empty table is
<Document/>. A table whose keys are the numbers 1 to n is a JSON list; any other table is a JSON
object with its keys as text, which an empty table is too.

The second form converts the save of one kind, accepts it by the rule of its kind and prints its JSON. The
kinds, each with the values it needs and no others (a missing, extra or repeated value is a usage error):

    snapshot   GenesisReport's own report (started_unix)
    timeline   GenesisReport's timeline mode, written by report.sh install --timeline (installed_at)
    equip      GenesisEquip's sweep, written by report.sh install --equip (started_unix, installed_at)

started_unix is the client's start (the start report.sh collect reads from client.pid, as Unix seconds)
and installed_at the add-on's install on the PC now (Unix seconds). Every kind passes the one rule
check_saved holds: bReported is true (the add-on sets it just before its reload), nReportedAt is not
before started_unix when the kind has it, and nInstalledAt is installed_at when the kind has it. A kind
adds its own checks:

    timeline   bTimeline is true, the timeline holds entries, and their nTime never go back and none is
               before nInstalledAt or after nReportedAt (the addon's os.time() at its save)
    equip      bSweep is true, the keys are exactly bSweep, bReported, nReportedAt, nInstalledAt,
               nItem2Build (the build of the client's archive index the Item2 table comes from), nFirstId,
               nLastId, strAnswers and tProfile, strAnswers has one character per id from nFirstId to
               nLastId (0 to 3 for 2 * IsEquippable + CanEquip, x for an id the client has no item data
               for), and tProfile holds the name, race, class, faction, level and gender the client gave
               for the logged-in character

The third form reads the JSON of a timeline (the second form's output), accepts it as the second form's
timeline kind does and prints one line per entry:

    <UTC time> game <seconds> <poll|event[ in|out]> combat <true|false> resource <n>/<max>

A value the entry lacks prints as -. Lua errors the addons raised follow as lines starting
"lua error". The last line is

    end saved <UTC nReportedAt> last entry <UTC time> finished <true|false>

(finished is bTimelineFinished): a timeline saved while a fight ran has finished false and a last
entry close to the save.

Exits 1, printing nothing to standard output, on a file that is not a saved-addon document or a save the kind
does not accept (the reason on standard error), and 2 on a usage error.
"""

import datetime
import json
import re
import sys
import xml.etree.ElementTree as ElementTree


def read_value(entry):
    """The Python value of one <N> element: a list, dict, number, text or boolean."""
    kind = entry.get("T")
    if kind == "t":
        return read_table(entry)
    text = entry.get("V", "")
    if kind == "b":
        if text not in ("+", "-"):
            raise ValueError(f"a boolean that is neither + nor -: {text!r}")
        return text == "+"
    if kind == "n":
        try:
            return int(text)
        except ValueError:
            return float(text)
    if kind == "s":
        return text
    raise ValueError(f"an entry of unknown type {kind!r}")


def read_table(element):
    """A table (a <Document> or a T="t" <N>) as a list when its keys are 1 to n, else a dict."""
    entries = []
    for entry in element:
        if entry.tag != "N":
            raise ValueError(f"an element <{entry.tag}> where <N> belongs")
        if entry.get("K") is not None:
            key = entry.get("K")
        elif entry.get("F") is not None:
            key = float(entry.get("F"))
            key = int(key) if key == int(key) else key
        else:
            raise ValueError("an <N> with neither K nor F")
        entries.append((key, read_value(entry)))
    keys = [key for key, _ in entries]
    if entries and all(isinstance(key, int) for key in keys) and sorted(keys) == list(range(1, len(entries) + 1)):
        return [value for _, value in sorted(entries, key=lambda entry: entry[0])]
    return {str(key): value for key, value in entries}


def convert(text):
    """The Python value of a saved-addon document's text."""
    root = ElementTree.fromstring(text)
    if root.tag != "Document":
        raise ValueError(f"the root element is <{root.tag}>, not <Document>")
    return read_table(root)


EQUIP_KEYS = {"bSweep", "bReported", "nReportedAt", "nInstalledAt", "nItem2Build", "nFirstId", "nLastId",
              "strAnswers", "tProfile"}
EQUIP_PROFILE = {"strName": str, "nRaceId": int, "nClassId": int, "nFactionId": int, "nLevel": int, "nGender": int}
EQUIP_ANSWER_CHARACTERS = "0123x"


def whole(value, kind=int):
    """Whether value is a kind (int by default), which a boolean is not although Python counts it as an int."""
    return isinstance(value, kind) and not isinstance(value, bool)


def check_finished(report):
    """Raises ValueError unless the save says it is finished (bReported = true)."""
    if not isinstance(report, dict) or report.get("bReported") is not True:
        raise ValueError("the save is unfinished (no bReported = true); the addon saves it when it reloads the interface")


def check_saved(report, started_unix=None, installed_at=None):
    """The rule every saved report passes, whichever add-on wrote it: raises ValueError, saying why, unless
    bReported is true (the add-on sets it just before its reload), nReportedAt is a number, not before started_unix
    when that is given (the client's start, Unix seconds: the client restores an earlier report and saves it
    again, so only the report's own time tells a session's from an earlier one's), and nInstalledAt is
    installed_at when that is given (the install on the PC now, not an earlier one)."""
    check_finished(report)
    reported_at = report.get("nReportedAt")
    if not whole(reported_at, (int, float)):
        raise ValueError("the save has no nReportedAt")
    if started_unix is not None:
        if reported_at < started_unix:
            raise ValueError(
                f"the save was made at Unix time {reported_at}, before the client started at {started_unix}; "
                "it belongs to an earlier session"
            )
    if installed_at is not None and report.get("nInstalledAt") != installed_at:
        raise ValueError(
            f"the save is from the install at Unix time {report.get('nInstalledAt')}, "
            f"not the one now on the PC ({installed_at}); it belongs to an earlier session"
        )


def convert_equip(text):
    """The report of a GenesisEquip sweep save, checked as a sweep: bSweep, exactly the keys the add-on
    writes, and an answer string of one character per id from nFirstId to nLastId, each 0 to 3 or x.
    ValueError, saying why, otherwise."""
    report = convert(text)
    if not isinstance(report, dict) or report.get("bSweep") is not True:
        raise ValueError("not a sweep save (no bSweep = true); install with --equip")
    check_finished(report)
    if set(report) != EQUIP_KEYS:
        raise ValueError(f"the sweep save has the keys {sorted(report)}, not {sorted(EQUIP_KEYS)}")
    for key in ("nReportedAt", "nInstalledAt", "nItem2Build", "nFirstId", "nLastId"):
        if not whole(report[key]):
            raise ValueError(f"{key} is not a whole number: {report[key]!r}")
    answers = report["strAnswers"]
    if not isinstance(answers, str):
        raise ValueError(f"strAnswers is not text: {answers!r}")
    ids = report["nLastId"] - report["nFirstId"] + 1
    if len(answers) != ids:
        raise ValueError(
            f"strAnswers holds {len(answers)} characters but the ids {report['nFirstId']} to {report['nLastId']} are {ids}"
        )
    bad = set(answers) - set(EQUIP_ANSWER_CHARACTERS)
    if bad:
        index = next(index for index, character in enumerate(answers) if character in bad)
        raise ValueError(
            f"strAnswers character {index + 1} (id {report['nFirstId'] + index}) is {answers[index]!r}, "
            f"not one of {', '.join(EQUIP_ANSWER_CHARACTERS)}"
        )
    return report


def check_equip(report, started_unix, installed_at):
    """Raises ValueError, saying why, unless the sweep report passes check_saved and holds each fact of
    the character the client reported (tProfile)."""
    check_saved(report, started_unix, installed_at)
    profile = report["tProfile"]
    if not isinstance(profile, dict):
        raise ValueError("tProfile holds no facts")
    for key, kind in EQUIP_PROFILE.items():
        value = profile.get(key)
        if not whole(value, kind):
            raise ValueError(f"tProfile lacks {key} as {kind.__name__} (the client gave {value!r})")


def check_timeline(report, installed_at):
    """Raises ValueError, saying why, unless the report is a timeline from the install at installed_at."""
    if not isinstance(report, dict) or report.get("bTimeline") is not True:
        raise ValueError("not a timeline report (no bTimeline = true); install with --timeline")
    check_saved(report, installed_at=installed_at)
    entries = report.get("arTimeline")
    if not isinstance(entries, list) or not entries:
        raise ValueError("the timeline holds no entries")
    reported_at = report["nReportedAt"]
    previous = installed_at
    for index, entry in enumerate(entries, start=1):
        moment = entry.get("nTime") if isinstance(entry, dict) else None
        if not isinstance(moment, (int, float)):
            raise ValueError(f"entry {index} has no nTime")
        if moment < previous:
            raise ValueError(f"entry {index} is at {moment}, before {previous}")
        if moment > reported_at:
            raise ValueError(f"entry {index} is at {moment}, after the report's nReportedAt {reported_at}")
        previous = moment


def utc_text(unix_seconds):
    """Unix seconds as a UTC time, 2026-11-05T00:10:39Z."""
    return f"{datetime.datetime.fromtimestamp(unix_seconds, datetime.timezone.utc):%Y-%m-%dT%H:%M:%SZ}"


def timeline_lines(report):
    """One text line per timeline entry, one per Lua error the report holds, then the end line: when
    the report was saved, the last entry's time and whether the addon's minutes ran out, so a save
    made in the middle of a fight shows as one."""
    def shown(value):
        if value is None:
            return "-"
        return str(value).lower() if isinstance(value, bool) else str(value)

    lines = []
    for entry in report["arTimeline"]:
        source = entry.get("strSource", "-")
        if source == "event":
            source += " in" if entry.get("bEventInCombat") else " out"
        lines.append(
            f"{utc_text(entry['nTime'])} game {shown(entry.get('nGameTime'))} {source} "
            f"combat {shown(entry.get('bInCombat'))} "
            f"resource {shown(entry.get('nResource'))}/{shown(entry.get('nMaxResource'))}"
        )
    errors = report.get("tLuaErrorEvents")
    for error in errors if isinstance(errors, list) else []:
        lines.append(f"lua error {error.get('strAddon', '-')}: {error.get('strError', '-')}")
    lines.append(
        f"end saved {utc_text(report['nReportedAt'])} last entry {utc_text(report['arTimeline'][-1]['nTime'])} "
        f"finished {shown(report.get('bTimelineFinished') is True)}"
    )
    return lines


# The kinds of save --save accepts: how to read the XML, the check of the kind and the values the check
# takes (report.sh passes exactly these).
SAVE_KINDS = {
    "snapshot": (convert, check_saved, ("started_unix",)),
    "timeline": (convert, check_timeline, ("installed_at",)),
    "equip": (convert_equip, check_equip, ("started_unix", "installed_at")),
}
USAGE = """usage: python3 -I report_xml.py <file.xml>
       python3 -I report_xml.py --save <snapshot|timeline|equip> <file.xml> [started_unix=<n>] [installed_at=<n>]
                (snapshot takes started_unix, timeline installed_at, equip both: no other value)
       python3 -I report_xml.py --lines <report.json> installed_at=<n>"""


def values_of(names, given):
    """The whole numbers of the name=<n> arguments in given, or None unless they are exactly the names."""
    values = {}
    for argument in given:
        name, equals, text = argument.partition("=")
        if not equals or name in values or not re.fullmatch(r"[0-9]+", text):
            return None
        values[name] = int(text)
    return values if set(values) == set(names) else None


def run(path, read, check, show):
    """Reads the file at path, checks what read makes of its text and prints show of it: 0, or 1 with the reason
    on standard error (nothing on standard output) when the file cannot be read or a check refuses it."""
    try:
        with open(path, encoding="utf-8") as saved:
            report = read(saved.read())
        check(report)
        text = show(report)
    except (OSError, ValueError, ElementTree.ParseError) as error:
        print(f"report_xml: {path}: {error}", file=sys.stderr)
        return 1
    print(text)
    return 0


def main(arguments):
    form = arguments[1] if len(arguments) > 1 else ""
    as_json = lambda report: json.dumps(report, indent=2)
    if form == "--save" and len(arguments) >= 4 and arguments[2] in SAVE_KINDS:
        read, check, names = SAVE_KINDS[arguments[2]]
        values = values_of(names, arguments[4:])
        if values is not None:
            return run(arguments[3], read, lambda report: check(report, **values), as_json)
    elif form == "--lines" and len(arguments) == 4:
        values = values_of(("installed_at",), arguments[3:])
        if values is not None:
            return run(arguments[2], json.loads, lambda report: check_timeline(report, **values),
                       lambda report: "\n".join(timeline_lines(report)))
    elif len(arguments) == 2 and not form.startswith("--"):
        return run(form, convert, lambda report: None, as_json)
    print(USAGE, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
