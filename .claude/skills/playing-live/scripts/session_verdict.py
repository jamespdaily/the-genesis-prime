"""Checks what a session brought back against the character the database saved.

    python3 -I session_verdict.py <session folder>
    python3 -I session_verdict.py --equip <session folder>

Reads <folder>/report.json (report.sh collect, from the client's state report), <folder>/failures.txt
and <folder>/Errors (client-log.sh collect), <folder>/client-end.txt (what client.sh stop found, as
session.sh writes it), and the saved row of the character the report names: the play account's
character whose name equals the report's strName, read by psql from the database the PG* variables
name. GENESIS_PLAY_ACCOUNT names the account.

With --equip the report is GenesisEquip's sweep (report.sh collect --equip), compared with the server's
line in <folder>/server-equip.txt (tools/equip_string); the failures, Errors and client-end checks hold too.
The ids where the answers differ, the server did not read the prerequisite or the client has no row print
up to 200 each, and <folder>/equip-ids.txt holds every one.

Prints one line per check, "ok" or "FAIL" and what was compared, and exits 1 when any check fails.
An input that cannot be read fails the check that needs it and no other. A value the report leaves
out fails its check; a table with no entry is empty, as report_xml.py writes it.
"""

import json
import math
import os
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import item2_build  # noqa: E402

# How far the client's position may be from the saved place, in game units.
POSITION_TOLERANCE = 1.0

ROW_QUERY = """select level, path, position_x, position_y, position_z
from character join account using (account_id)
where account.login_name = :'account' and character.name = :'name';"""


class InputError(Exception):
    """An input of the checks could not be read; the text says why."""


def is_number(value):
    """Whether the value is a JSON number (a boolean is not)."""
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def read_report(folder):
    """The report in report.json: an object that names its character."""
    try:
        with open(os.path.join(folder, "report.json"), encoding="utf-8") as file:
            report = json.load(file)
    except (OSError, ValueError) as error:
        raise InputError(f"report.json: {error}") from error
    if not isinstance(report, dict):
        raise InputError("report.json is not an object")
    if not isinstance(report.get("strName"), str):
        raise InputError(f"strName = {report.get('strName')!r}")
    return report


def read_row(account, name):
    """The saved row as (level, path, x, y, z)."""
    try:
        done = subprocess.run(
            ["psql", "-X", "-q", "-A", "-t", "-F", " ", "-v", "ON_ERROR_STOP=1",
             "-v", f"account={account}", "-v", f"name={name}", "-f", "-"],
            input=ROW_QUERY, capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired) as error:
        raise InputError(f"psql did not run: {error}") from error
    if done.returncode != 0:
        raise InputError(f"psql failed: {done.stderr.strip()}")
    rows = done.stdout.strip().splitlines()
    if len(rows) != 1:
        raise InputError(f"{len(rows)} rows for account {account!r}, character {name!r}")
    level, path, x, y, z = rows[0].split(" ")
    return int(level), int(path), float(x), float(y), float(z)


def failure_count(folder):
    """The count on the last line of failures.txt, written as client-log.sh's failures prints it:
    "<n> failure line(s)"."""
    try:
        with open(os.path.join(folder, "failures.txt"), encoding="utf-8") as file:
            lines = file.read().strip().splitlines()
    except OSError as error:
        raise InputError(f"failures.txt: {error}") from error
    found = re.fullmatch(r"(\d+) failure line\(s\)", lines[-1]) if lines else None
    if found is None:
        raise InputError("failures.txt does not end with a failure count")
    return int(found.group(1))


def error_reports(folder):
    """The names of the client's error reports client-log.sh collect copied into the folder."""
    try:
        return sorted(os.listdir(os.path.join(folder, "Errors")))
    except FileNotFoundError:
        return []
    except OSError as error:
        raise InputError(f"Errors: {error}") from error


def client_end(folder):
    """What client.sh stop found at the end of the session: "closed" or "gone"."""
    try:
        with open(os.path.join(folder, "client-end.txt"), encoding="utf-8") as file:
            found = file.read().strip()
    except OSError as error:
        raise InputError(f"client-end.txt: {error}") from error
    if found not in ("closed", "gone"):
        raise InputError(f"client-end.txt holds {found!r}, not closed or gone")
    return found


def check_report(report, row):
    """Every check of the report against the saved row (level, path, x, y, z)."""
    checks = []

    def expect(label, key, wanted):
        got = report.get(key)
        checks.append((label, got is wanted, f"{key} = {got!r}"))

    expect("the report is finished", "bReported", True)
    expect("the player is alive", "bDead", False)
    health = report.get("nHealth")
    checks.append(("the player has health", is_number(health) and health > 0, f"nHealth = {health!r}"))
    expect("the player's unit is controlled", "bControlled", True)
    expect("the player's model is loaded", "bModelLoaded", True)

    level, path, x, y, z = row
    checks.append(("the level is the saved level", report.get("nLevel") == level,
                   f"nLevel = {report.get('nLevel')!r}, saved {level}"))
    checks.append(("the path is the saved path", report.get("ePath") == path,
                   f"ePath = {report.get('ePath')!r}, saved {path}"))
    position = report.get("tPos")
    axes = [position.get(axis) for axis in ("x", "y", "z")] if isinstance(position, dict) else []
    if len(axes) == 3 and all(is_number(axis) for axis in axes):
        distance = math.dist(axes, (x, y, z))
        checks.append(("the position is the saved place", distance <= POSITION_TOLERANCE,
                       f"{distance:.3f} units from the saved place (at most {POSITION_TOLERANCE}); "
                       f"saved at ({x}, {y}, {z})"))
    else:
        checks.append(("the position is the saved place", False, f"tPos = {position!r}"))

    for label, key in (("no addon raised an error", "tAddonErrors"),
                       ("no Lua error event was raised", "tLuaErrorEvents")):
        errors = report.get(key)
        if not isinstance(errors, (dict, list)):
            checks.append((label, False, f"{key} = {errors!r}"))
        elif errors:
            names = sorted(errors) if isinstance(errors, dict) else [event.get("strAddon") for event in errors]
            checks.append((label, False, f"{key} holds {len(errors)} entries, from {names}"))
        else:
            checks.append((label, True, f"{key} is empty"))
    return checks


def judged(label, read, judge):
    """The checks `judge` makes of what `read` returns; when `read` raises InputError, one failed
    check named `label` with the reason."""
    try:
        value = read()
    except InputError as error:
        return [(label, False, str(error))]
    return judge(value)


def single(label, read, judge):
    """One check named `label`: `judge` of what `read` returns gives its (ok, detail); when `read`
    raises InputError, it fails with the reason."""
    try:
        value = read()
    except InputError as error:
        return (label, False, str(error))
    ok, detail = judge(value)
    return (label, ok, detail)


def report_checks(report, account):
    """The report's own checks, and those against the saved row of the character it names."""
    named = ("the report names a character", True, f"strName = {report['strName']!r}")
    return [named] + judged("the saved character is read",
                            lambda: read_row(account, report["strName"]),
                            lambda row: check_report(report, row))


def read_account():
    """The play account's login name, from GENESIS_PLAY_ACCOUNT."""
    account = os.environ.get("GENESIS_PLAY_ACCOUNT")
    if not account:
        raise InputError("GENESIS_PLAY_ACCOUNT is not set")
    return account


def client_checks(folder):
    """The checks of the client's own health in any session: no failure logged, no error report, and
    still running when client.sh stop came."""
    return [single("the client logged no failure", lambda: failure_count(folder),
                   lambda count: (count == 0, f"{count} failure line(s)")),
            single("the client wrote no error report", lambda: error_reports(folder),
                   lambda names: (not names, f"{len(names)} in Errors: {names}" if names
                                  else "none in Errors")),
            single("the client ran to the end of the session", lambda: client_end(folder),
                   lambda found: (found == "closed", "client.sh stop closed it" if found == "closed"
                                  else "client.sh stop found it no longer running"))]


def run(folder):
    """The checks of the session in the folder, as (label, ok, detail) lines."""
    checks = judged("the report is read", lambda: read_report(folder),
                    lambda report: judged("the account is known", read_account,
                                          lambda account: report_checks(report, account)))
    return checks + client_checks(folder)


# The most ids of one kind the equip verdict prints; the folder's file of ids has every one.
LISTED_IDS = 200
EQUIP_IDS_FILE = "equip-ids.txt"

# The digits the add-on writes, and those the server writes: the server adds ? for an id it cannot judge.
CLIENT_ANSWERS = "0123x"
SERVER_ANSWERS = "0123x?"


def read_equip_report(folder):
    """The equip report in report.json: a finished sweep that starts at id 1, with its answers."""
    try:
        with open(os.path.join(folder, "report.json"), encoding="utf-8") as file:
            report = json.load(file)
    except (OSError, ValueError) as error:
        raise InputError(f"report.json: {error}") from error
    if not isinstance(report, dict):
        raise InputError("report.json is not an object")
    if report.get("bSweep") is not True or report.get("bReported") is not True:
        raise InputError(f"bSweep = {report.get('bSweep')!r}, bReported = {report.get('bReported')!r}")
    if report.get("nFirstId") != 1:
        raise InputError(f"nFirstId = {report.get('nFirstId')!r}, not 1")
    answers = report.get("strAnswers")
    if not isinstance(answers, str) or set(answers) - set(CLIENT_ANSWERS):
        raise InputError("strAnswers is not a string of the digits 0 to 3 and x")
    return report


def read_server_equip(folder):
    """The server's line in server-equip.txt as ((race, gender, faction, class, level), digits)."""
    try:
        with open(os.path.join(folder, "server-equip.txt"), encoding="utf-8") as file:
            fields = file.read().split()
    except OSError as error:
        raise InputError(f"server-equip.txt: {error}") from error
    if len(fields) != 6 or not all(field.isdigit() for field in fields[:5]) or set(fields[5]) - set(SERVER_ANSWERS):
        raise InputError(
            "server-equip.txt is not '<race> <gender> <faction> <class> <level> <digits of 0 to 3, x and ?>'"
        )
    return tuple(int(field) for field in fields[:5]), fields[5]


def build_check(report):
    """The check that the add-on saved the build of the Mac's tables."""
    label = "the add-on saved the Mac's Item2 build"
    mac = item2_build.mac_build()
    saved = report.get("nItem2Build")
    if saved is None:
        return (label, False, f"the report has no nItem2Build; Mac {mac}")
    return (label, saved == mac, f"client {saved}, Mac {mac}")


def profile_check(report, server_profile):
    """The check that the report's character is the one the server's string is for."""
    label = "the report holds the profile the server's string is for"
    profile = report.get("tProfile")
    if not isinstance(profile, dict):
        return (label, False, "the report has no tProfile")
    keys = ("nRaceId", "nGender", "nFactionId", "nClassId", "nLevel")
    client = tuple(profile.get(key) for key in keys)
    text = lambda values: (f"race {values[0]}, gender {values[1]}, faction {values[2]}, class {values[3]}, "
                           f"level {values[4]}")
    if client != server_profile:
        return (label, False, f"client {text(client)}; server {text(server_profile)}")
    return (label, True, text(client))


def equip_class(client, server):
    """How one id's answers compare: "equal", "unread" (the server cannot judge it), "no row" (the
    client has none, the server answers) or "differs"."""
    if client == server:
        return "equal"
    if server == "?":
        return "unread"
    if client == "x" and server in "0123":
        return "no row"
    return "differs"


def equip_checks(folder):
    """The checks of an equip sitting in the folder, as (label, ok, detail) lines: those of the
    answers, then those of the client's health."""
    return judged("the report is read", lambda: read_equip_report(folder),
                  lambda report: equip_report_checks(folder, report)) + client_checks(folder)


def equip_report_checks(folder, report):
    """The checks of a readable equip report. A build that is not the Mac's, a server string that cannot
    be read, a profile that is not the server's and strings of unequal length each end the checks
    there: no comparison of the answers is made across them."""
    checks = [("the report is read", True, f"{len(report['strAnswers'])} answers"), build_check(report)]
    if not checks[-1][1]:
        return checks
    return checks + judged("the server's string is read", lambda: read_server_equip(folder),
                           lambda server: compare_equip(folder, report, *server))


def compare_equip(folder, report, server_profile, server_answers):
    """The profile and length checks, and when they pass the comparison of each id's answers."""
    client_answers = report["strAnswers"]
    checks = [profile_check(report, server_profile),
              ("the client's string is as long as the server's", len(client_answers) == len(server_answers),
               f"client {len(client_answers)}, server {len(server_answers)}")]
    if not all(ok for _, ok, _ in checks):
        return checks
    kinds = {"equal": [], "unread": [], "no row": [], "differs": []}
    for index, (client, server) in enumerate(zip(client_answers, server_answers), start=1):
        kinds[equip_class(client, server)].append((index, client, server))
    checks.append(("the counts add up", True,
                   f"{len(client_answers)} ids = {len(kinds['equal'])} equal + {len(kinds['differs'])} differ"
                   f" + {len(kinds['unread'])} server did not read + {len(kinds['no row'])} client has no row"))
    checks.append(single("the ids are saved in the folder", lambda: write_equip_ids(folder, kinds),
                         lambda path: (True, f"every id not equal is in {path}")))
    for kind, listing in (("differs", lambda i, c, s: (f"id {i} differs", False, f"client {c}, server {s}")),
                          ("unread", lambda i, c, s: (f"id {i}", True, f"server did not read: client says {c}")),
                          ("no row", lambda i, c, s: (f"id {i}", True, "client has no row"))):
        checks += [listing(*entry) for entry in kinds[kind][:LISTED_IDS]]
        if len(kinds[kind]) > LISTED_IDS:
            checks.append((f"the list of ids with {kind} is cut", True,
                           f"{LISTED_IDS} of {len(kinds[kind])} shown; all are in {EQUIP_IDS_FILE}"))
    return checks


def write_equip_ids(folder, kinds):
    """Writes every id of the kinds that are not equal to <folder>/equip-ids.txt, one per line as
    "<kind> <id> client <answer> server <answer>", and returns the file's path."""
    path = os.path.join(folder, EQUIP_IDS_FILE)
    try:
        with open(path, "w", encoding="utf-8") as file:
            for kind in ("differs", "unread", "no row"):
                for index, client, server in kinds[kind]:
                    file.write(f"{kind} {index} client {client} server {server}\n")
    except OSError as error:
        raise InputError(f"{EQUIP_IDS_FILE}: {error}") from error
    return path


def main(arguments):
    if len(arguments) == 3 and arguments[1] == "--equip":
        checks = equip_checks(arguments[2])
    elif len(arguments) == 2:
        checks = run(arguments[1])
    else:
        print("usage: python3 -I session_verdict.py [--equip] <session folder>", file=sys.stderr)
        return 2
    for label, ok, detail in checks:
        print(f"{'ok  ' if ok else 'FAIL'} {label}: {detail}")
    return 0 if all(ok for _, ok, _ in checks) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
