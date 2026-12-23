"""The setup check: names every part this machine is missing, with its fix.

It runs before anything else, and the full check runs it first. It checks
every part, prints each missing one with what was found and how to fix it,
then exits non-zero. It installs nothing.

Settings come from the environment; on a development machine
$GENESIS_HOME/env.sh (default ~/.genesis-prime/env.sh) sets them, and
./setup-check and the full check read it (scripts/setup/environment.sh).
GENESIS_NO_CLIENT=1 marks a machine without the client, such as a fork's CI: the
client and the client query process are not checked there.
GENESIS_NO_QUERY_PROCESS=1 marks a machine that has the client's files
and no Ghidra, such as CI with the client's data (scripts/data/client_data.sh): the
client query process is not checked there, the client's files still are.
GENESIS_NO_ORACLE=1 marks a machine that runs no client oracle, such as a CI leg other than
client-suite: the oracle's venv (scripts/setup/oracle_venv.sh) is not checked there.

Usage: ./setup-check
"""

import hashlib
import os
import re
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Mapping

REPOSITORY = Path(__file__).resolve().parent.parent.parent
SCRIPTS = Path(".claude") / "skills" / "decoding-the-client" / "scripts"
sys.path.insert(0, str(REPOSITORY / SCRIPTS))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import extract_tables  # noqa: E402
import ghidra_env  # noqa: E402

TARGET_BUILD = extract_tables.TARGET_BUILD
POSTGRES_MAJOR = 18  # Jim's choice
CLOCK_TOLERANCE_SECONDS = 1.0


@dataclass(frozen=True)
class Missing:
    part: str  # what is missing, as the reader knows it: "Postgres 18", "Gleam 1.19.2"
    found: str  # what is there instead, or "nothing"
    fix: str  # what to do, as a command or a setting where one exists


@dataclass(frozen=True)
class Machine:
    """What a check may look at, so a test can plant a machine missing a part."""

    env: Mapping[str, str]
    repository: Path
    run: Callable[[list[str]], tuple[int, str]]  # a command -> (exit code, stdout and stderr)


def tool_versions(machine: Machine) -> dict[str, str]:
    """The pinned versions in .tool-versions: tool -> version."""
    pins = {}
    for line in (machine.repository / ".tool-versions").read_text().splitlines():
        fields = line.split()
        if len(fields) >= 2 and not line.startswith("#"):
            pins[fields[0]] = fields[1]
    return pins


def _no_client(machine: Machine) -> bool:
    return machine.env.get("GENESIS_NO_CLIENT") == "1"


def _first_line(text: str) -> str:
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    return lines[0] if lines else "no output"


def _tool(machine: Machine, tool: str, name: str, command: list[str], pattern: str, also: str = "") -> list[Missing]:
    """A tool whose version command prints the first match of pattern; `also` is
    more fix text after the asdf command."""
    pinned = tool_versions(machine)[tool]
    part = "%s %s" % (name, pinned)
    fix = "install %s %s, the version in .tool-versions (asdf install %s %s%s)" % (name, pinned, tool, pinned, also)
    return _pinned(machine, part, pinned, fix, command, pattern)


def _pinned(machine: Machine, part: str, pinned: str, fix: str, command: list[str], pattern: str) -> list[Missing]:
    """One Missing unless `command` succeeds and prints, on a line `pattern` matches with the version as
    its first group, the pinned version."""
    code, output = machine.run(command)
    if code != 0:
        return [Missing(part, "nothing" if code == 127 else _first_line(output), fix)]
    found = re.search(pattern, output, re.MULTILINE)
    if not found:
        return [Missing(part, _first_line(output), fix)]
    if found.group(1) != pinned:
        return [Missing(part, "version %s" % found.group(1), fix)]
    return []


def check_gleam(machine: Machine) -> list[Missing]:
    return _tool(machine, "gleam", "Gleam", ["gleam", "--version"], r"^gleam (\S+)")


OTP_VERSION_COMMAND = (
    '{ok, V} = file:read_file(filename:join([code:root_dir(), "releases", '
    'erlang:system_info(otp_release), "OTP_VERSION"])), io:format("~s~n", [string:trim(V)]), halt().'
)


def check_erlang(machine: Machine) -> list[Missing]:
    """The erl on PATH is OTP as pinned. Homebrew's `erlang` is the Mac's, and the
    pin is the version it holds; the release image and CI install the pin."""
    return _tool(machine, "erlang", "Erlang/OTP", ["erl", "-noshell", "-eval", OTP_VERSION_COMMAND],
                 r"^(\d+(?:\.\d+)*)\s*$",
                 "; on a Mac with Homebrew, brew upgrade erlang then brew pin erlang when its OTP is older than"
                 " the pin; Homebrew cannot install an older OTP, so when its OTP is newer, move the erlang pin"
                 " in .tool-versions to it in a pull request")


def check_rebar(machine: Machine) -> list[Missing]:
    return _tool(machine, "rebar", "rebar3", ["rebar3", "version"], r"^rebar (\S+)")


def check_manifest(machine: Machine) -> list[Missing]:
    code, output = machine.run(["git", "-C", str(machine.repository), "ls-files", "--error-unmatch", "manifest.toml"])
    if code == 0:
        return []
    return [Missing("manifest.toml tracked by git", _first_line(output), "git add manifest.toml, and commit it")]


def _postgres_address(machine: Machine) -> tuple[str, str, str]:
    """The Postgres the machine's environment names: PGHOST, PGPORT and PGUSER, with the
    defaults the full check uses (the socket directory /tmp, port 5433, user postgres)."""
    return (
        machine.env.get("PGHOST") or "/tmp",
        machine.env.get("PGPORT") or "5433",
        machine.env.get("PGUSER") or "postgres",
    )


def check_postgres(machine: Machine) -> list[Missing]:
    """Reachable at PGHOST, PGPORT and PGUSER; major version 18; its clock
    within 1 second of this machine's; built with ICU, whose collation
    "und-x-icu" the character name index folds case with."""
    host, port, user = _postgres_address(machine)
    part = "Postgres %d" % POSTGRES_MAJOR
    query = (
        "select current_setting('server_version_num'), extract(epoch from clock_timestamp()), "
        "exists (select from pg_collation where collname = 'und-x-icu')"
    )
    before = time.time()
    code, output = machine.run(["psql", "-X", "-At", "-h", host, "-p", port, "-U", user, "-d", "postgres", "-c", query])
    after = time.time()
    if code != 0:
        fix = "start Postgres %d at %s:%s as %s, or set PGHOST, PGPORT and PGUSER in env.sh" % (POSTGRES_MAJOR, host, port, user)
        return [Missing(part, "nothing reachable at %s:%s as %s (%s)" % (host, port, user, _first_line(output)), fix)]
    number, _, rest = output.strip().partition("|")
    epoch, _, icu = rest.partition("|")
    major = int(number) // 10000
    if major != POSTGRES_MAJOR:
        fix = "run Postgres %d at %s:%s (found major version %d)" % (POSTGRES_MAJOR, host, port, major)
        return [Missing(part, "major version %d" % major, fix)]
    missing = []
    # The clock was read at some moment of the call, which a slow machine makes seconds long.
    offset = float(epoch) - min(max(float(epoch), before), after)
    if abs(offset) > CLOCK_TOLERANCE_SECONDS:
        fix = "set this machine's clock, or the server's, from the network time (sudo sntp -sS time.apple.com)"
        missing.append(Missing("%s clock within %g second of this machine's" % (part, CLOCK_TOLERANCE_SECONDS),
                               "its clock is %+.1f seconds from this machine's" % offset, fix))
    if icu.strip() != "t":
        fix = "run a Postgres built with ICU (the Homebrew, Debian and apt.postgresql.org builds are; a source build needs --with-icu)"
        missing.append(Missing("%s built with ICU (collation und-x-icu)" % part,
                               "no collation und-x-icu: Postgres was built without ICU", fix))
    return missing


IMPORT_COMMAND = "gleam run -m tools/import_world_data"


def check_world_data(machine: Machine) -> list[Missing]:
    """Where GENESIS_WORLD_DATA is set: every file the play database's content_import
    lists is in that folder with the SHA-256 recorded when it was imported, so a
    changed or missing file of the world database is named with the import command
    that brings the database level with it, one line for each file. The play
    database is PGDATABASE at PGHOST, PGPORT and PGUSER (default postgres); one that
    cannot be read, or has no content_import (the migrations have not run), lists no
    file, and the Postgres check and the server's migration check say why."""
    folder = machine.env.get("GENESIS_WORLD_DATA")
    if not folder:
        return []
    host, port, user = _postgres_address(machine)
    database = machine.env.get("PGDATABASE") or "postgres"
    code, output = machine.run(
        ["psql", "-X", "-At", "-h", host, "-p", port, "-U", user, "-d", database, "-c",
         "select file, sha256 from content_import order by file"]
    )
    if code != 0:
        return []
    missing = []
    for line in output.splitlines():
        file, _, recorded = line.strip().partition("|")
        if not file:
            continue
        path = Path(folder) / file
        part = "the world database's %s as the play database imported it" % file
        if not path.is_file():
            missing.append(Missing(part, "no file at %s" % path,
                                   "put %s in the folder GENESIS_WORLD_DATA names, or set it in env.sh" % file))
            continue
        found = hashlib.sha256(path.read_bytes()).hexdigest()
        if found != recorded:
            missing.append(Missing(part, "the file's SHA-256 is %s, the database recorded %s" % (found[:12], recorded[:12]),
                                   "import it again: %s" % IMPORT_COMMAND))
    return missing


def check_client(machine: Machine) -> list[Missing]:
    """WildStar64.exe with the pinned SHA-256, and every Patch/*.index on the
    target build."""
    pin = ghidra_env.CLIENT_SHA256
    given = machine.env.get("WILDSTAR_CLIENT_EXE")
    if not given:
        return [Missing("WildStar64.exe with SHA-256 %s" % pin, "nothing",
                        "set WILDSTAR_CLIENT_EXE to the client's Client64/WildStar64.exe in env.sh")]
    exe = Path(given)
    missing = []
    if not exe.is_file():
        missing.append(Missing("WildStar64.exe with SHA-256 %s" % pin, "nothing",
                               "point WILDSTAR_CLIENT_EXE at the client's Client64/WildStar64.exe in env.sh"))
    else:
        digest = hashlib.sha256(exe.read_bytes()).hexdigest()
        if digest != pin:
            missing.append(Missing("WildStar64.exe with SHA-256 %s" % pin, "SHA-256 %s at %s" % (digest, exe),
                                   "restore the client's own WildStar64.exe, SHA-256 %s" % pin))
    return missing + _indexes(exe.parent.parent / "Patch")


def _indexes(patch_dir: Path) -> list[Missing]:
    indexes = sorted(patch_dir.glob("*.index"))
    if not indexes:
        return [Missing("the client's Patch/*.index on build %d" % TARGET_BUILD, "nothing in %s" % patch_dir,
                        "restore the client's Patch folder, next to Client64")]
    missing = []
    for index in indexes:
        build, why = extract_tables.build_of_index(index.read_bytes())
        if build == TARGET_BUILD:
            continue
        if build is None:
            missing.append(Missing("Patch/%s as an archive index" % index.name, "not an archive index: %s" % why,
                                   "restore the client's own %s (a PACK container holding an AIDX block)" % index.name))
        else:
            missing.append(Missing("Patch/%s on build %d" % (index.name, TARGET_BUILD), "build %d" % build,
                                   "update the client to build %d, so every Patch/*.index carries it" % TARGET_BUILD))
    return missing


QUERY_PROCESS_VARIABLES = {
    "GENESIS_GHIDRA_DIR": "$HOME/.genesis-prime/ghidra_%s_PUBLIC" % ghidra_env.GHIDRA_VERSION,
    "GENESIS_GHIDRA_PROJECT_DIR": "$HOME/genesis-prime-ghidra",
    "WILDSTAR_CLIENT_EXE": "<the client folder>/Client64/WildStar64.exe",
    "JAVA_HOME": "$(brew --prefix openjdk@%d)/libexec/openjdk.jdk/Contents/Home" % ghidra_env.JDK_MAJOR,
    "GENESIS_PYGHIDRA_PYTHON": "$HOME/.genesis-prime/pyghidra-venv/bin/python",
}

# Run by the query process's interpreter: ghidra_env's checks, except the
# client's hash, which check_client owns (the interpreter's own file stands in
# for the client, with its own hash as the pin). One line per failure; exit 1
# when there is one, exit 2 on anything unexpected.
QUERY_PROCESS_SNIPPET = """
import hashlib, sys
from pathlib import Path
try:
    scripts, ghidra_dir, project_dir, java_home = sys.argv[1:5]
    sys.path.insert(0, scripts)
    import ghidra_env
    stand_in = Path(sys.executable)
    ghidra_env.CLIENT_SHA256 = hashlib.sha256(stand_in.read_bytes()).hexdigest()
    settings = ghidra_env.Settings(Path(ghidra_dir), Path(project_dir), stand_in, Path(java_home))
    try:
        ghidra_env.check_parts(settings)
    except ghidra_env.WrongVersion as failure:
        print(failure)
        sys.exit(1)
except Exception:
    import traceback
    traceback.print_exc()
    sys.exit(2)
"""


def check_query_process(machine: Machine) -> list[Missing]:
    """The client query process's pinned parts (ghidra_env.check_parts) and
    its environment, with a project path Ghidra accepts."""
    missing = []
    for name, value in QUERY_PROCESS_VARIABLES.items():
        if not machine.env.get(name):
            missing.append(Missing("%s for the client query process" % name, "nothing",
                                   "add export %s=%s to env.sh (GENESIS_HOME/env.sh)" % (name, value)))
    if missing:
        return missing
    env = machine.env
    for folder in Path(env["GENESIS_GHIDRA_PROJECT_DIR"]).parts:
        if folder.startswith(".") and folder not in (".", ".."):
            missing.append(Missing("Ghidra project path %s" % env["GENESIS_GHIDRA_PROJECT_DIR"],
                                   "the folder %r starts with '.', which Ghidra refuses" % folder,
                                   "set GENESIS_GHIDRA_PROJECT_DIR to a path with no folder starting with '.' in env.sh"))
            break
    interpreter = env["GENESIS_PYGHIDRA_PYTHON"]
    code, output = machine.run([
        interpreter, "-I", "-c", QUERY_PROCESS_SNIPPET, str(machine.repository / SCRIPTS),
        env["GENESIS_GHIDRA_DIR"], env["GENESIS_GHIDRA_PROJECT_DIR"], env["JAVA_HOME"],
    ])
    if code == 0:
        return missing
    if code != 1:
        return missing + [Missing("GENESIS_PYGHIDRA_PYTHON %s runs the query process's checks" % interpreter,
                                  "exit %d: %s" % (code, _first_line(output)),
                                  "set GENESIS_PYGHIDRA_PYTHON in env.sh to the python of a venv with PyGhidra %s" % ghidra_env.PYGHIDRA_VERSION)]
    return missing + [_query_failure(line.strip()) for line in output.splitlines() if line.strip()]


ORACLE_REQUIREMENTS = Path("scripts") / "setup" / "oracle-requirements.txt"
ORACLE_SCRIPT = "scripts/setup/oracle_venv.sh"
# Run by the oracle's venv python. A failure leaves one line that says why (a traceback's first line
# does not), so the Missing's `found` is that line.
ORACLE_SNIPPET = """
import sys
try:
    import unicorn
except ImportError as failure:
    sys.exit("%s: %s" % (type(failure).__name__, failure))
print(unicorn.__version__)
"""


def check_oracle(machine: Machine) -> list[Missing]:
    """The client oracle's venv: GENESIS_ORACLE_PYTHON runs and imports unicorn at the version
    scripts/setup/oracle-requirements.txt pins (the one place that holds it)."""
    python = machine.env.get("GENESIS_ORACLE_PYTHON")
    if not python:
        return [Missing("GENESIS_ORACLE_PYTHON for the client oracle", "nothing",
                        "run %s, then add export GENESIS_ORACLE_PYTHON=$HOME/.genesis-prime/oracle-venv/bin/python to env.sh"
                        " (GENESIS_HOME/env.sh)" % ORACLE_SCRIPT)]
    pinned = re.search(r"(?m)^unicorn==(\S+)", (machine.repository / ORACLE_REQUIREMENTS).read_text())[1]
    part = "unicorn %s in %s, the python GENESIS_ORACLE_PYTHON names for the client oracle" % (pinned, python)
    fix = "run %s, which builds the venv from %s" % (ORACLE_SCRIPT, ORACLE_REQUIREMENTS.as_posix())
    return _pinned(machine, part, pinned, fix, [python, "-I", "-c", ORACLE_SNIPPET], r"^(\d[\w.]*)\s*$")


def check_table_folder(machine: Machine) -> list[Missing]:
    """One Missing for the table folder (extract_tables.table_folder) when it
    does not hold every table the client's index lists under DB/, naming each
    missing table by its file name.

    The expected set is the client's own: ClientData.index in the Patch folder
    beside Client64, read with extract_tables.read_index and tables_of, so no
    count or list is written here. Only the names are compared; the contents
    were checked against the index's SHA-1 when extract_tables published them.
    An index that cannot be read is one Missing that names it and the error: the
    tables it lists cannot be known, and check_client reads only its header."""
    if not machine.env.get("WILDSTAR_CLIENT_EXE"):
        return []
    index = extract_tables.patch_folder(machine.env) / "ClientData.index"
    try:
        listed = extract_tables.tables_of(extract_tables.read_index(index.read_bytes()))
    except (OSError, ValueError, extract_tables.Corrupt) as unreadable:
        return [Missing(
            "ClientData.index read as a list of the client's tables",
            "cannot be read: %s" % unreadable,
            "restore the client's own Patch/ClientData.index (the client's install is damaged or another build)",
        )]
    folder = extract_tables.table_folder(machine.env)
    held = {path.name for path in folder.iterdir()} if folder.is_dir() else set()
    names = [file.path.split("/", 1)[1] for file in listed]
    missing = [name for name in names if name not in held]
    if not missing:
        return []
    found = "%d of the %d tables" % (len(names) - len(missing), len(names)) if folder.is_dir() else "no folder"
    return [Missing(
        "every table of the client's index in %s" % folder,
        "%s; missing: %s" % (found, ", ".join(missing)),
        "extract them: python3.13 -I scripts/setup/extract_tables.py",
    )]


def _query_failure(message: str) -> Missing:
    """One failure ghidra_env.check_parts raised, as a Missing."""
    if message.startswith("Ghidra"):
        part = "Ghidra %s" % ghidra_env.GHIDRA_VERSION
        fix = "unpack the official Ghidra %s release (%s) and set GENESIS_GHIDRA_DIR to it in env.sh" % (ghidra_env.GHIDRA_VERSION, ghidra_env.GHIDRA_RELEASE_ZIP)
    elif "decompiler" in message:
        part = "Ghidra %s macOS arm64 decompiler" % ghidra_env.GHIDRA_VERSION
        fix = "build the decompiler from the release's Ghidra/Features/Decompiler/src/decompile/cpp and install it as Ghidra/Features/Decompiler/os/mac_arm_64/decompile"
    elif message.startswith("JDK"):
        part = "JDK %d" % ghidra_env.JDK_MAJOR
        fix = "install JDK %d (brew install openjdk@%d) and set JAVA_HOME to it in env.sh" % (ghidra_env.JDK_MAJOR, ghidra_env.JDK_MAJOR)
    elif message.startswith("Python"):
        part = "Python %d.%d for PyGhidra" % ghidra_env.PYTHON_MINOR
        fix = "install Python %d.%d (brew install python@%d.%d) and make GENESIS_PYGHIDRA_PYTHON the python of a venv made with it" % (*ghidra_env.PYTHON_MINOR, *ghidra_env.PYTHON_MINOR)
    elif message.startswith("PyGhidra"):
        part = "PyGhidra %s" % ghidra_env.PYGHIDRA_VERSION
        fix = "install PyGhidra %s in the venv of GENESIS_PYGHIDRA_PYTHON (pip install pyghidra==%s)" % (ghidra_env.PYGHIDRA_VERSION, ghidra_env.PYGHIDRA_VERSION)
    else:
        part = "the client query process's parts"
        fix = "see the message; the pins are in %s/ghidra_env.py" % SCRIPTS
    return Missing(part, message, fix)


# A release's settings file, wherever the repository keeps it. Folders that are
# not the repository's own are not searched.
RELEASE_SETTINGS_FILES = ("vm.args", "vm.args.src")
NOT_THE_REPOSITORYS_FILES = (".git", "build")
# The flags that start Erlang distribution on a VM (`erl -name`, `erl -sname`),
# at the start of a vm.args line.
DISTRIBUTION_FLAG = re.compile(r"^\s*-(name|sname)(\s|$)")


def check_distribution(machine: Machine) -> list[Missing]:
    """One Missing for each line of a release's settings file that turns
    Erlang distribution on; nothing when there is no settings file.

    The server runs as one node, so a release must start its VM with no `-name`
    and no `-sname`. The settings file is any file named vm.args or vm.args.src
    in the repository (not under .git or build); a line starting with `#` is a
    comment, and a line whose first word is `-name` or `-sname` turns
    distribution on. What the release keeps (the issue that writes it must keep
    it, or extend this check): its VM flags in a file with one of those names,
    and distribution turned on only by those two flags, not by an environment
    variable or a setting of another file."""
    missing = []
    for folder, folders, files in os.walk(machine.repository):
        folders[:] = sorted(name for name in folders if name not in NOT_THE_REPOSITORYS_FILES)
        for name in sorted(files):
            if name not in RELEASE_SETTINGS_FILES:
                continue
            path = Path(folder) / name
            relative = path.relative_to(machine.repository).as_posix()
            for number, line in enumerate(path.read_text().splitlines(), 1):
                if DISTRIBUTION_FLAG.match(line):
                    missing.append(Missing(
                        "Erlang distribution off in the release's settings",
                        "%s line %d: %s" % (relative, number, line.strip()),
                        "remove the %s line from %s: the server runs as one node and uses no distribution" % (
                            line.split()[0], relative),
                    ))
    return missing


def check_all(machine: Machine) -> list[Missing]:
    """Every part's check, in order, skipping the client's parts where
    GENESIS_NO_CLIENT=1, the query process's where GENESIS_NO_QUERY_PROCESS=1 and the oracle's venv
    where GENESIS_NO_ORACLE=1.
    The world data's runs only where GENESIS_WORLD_DATA is set."""
    checks = [check_gleam, check_erlang, check_rebar, check_manifest, check_postgres, check_distribution,
              check_world_data]
    if not _no_client(machine):
        checks += [check_client, check_table_folder]
        if machine.env.get("GENESIS_NO_QUERY_PROCESS") != "1":
            checks.append(check_query_process)
        if machine.env.get("GENESIS_NO_ORACLE") != "1":
            checks.append(check_oracle)
    return [missing for check in checks for missing in check(machine)]


def real_machine() -> Machine:
    """This machine: the process's environment, this repository, and commands
    run as subprocesses with that environment."""
    env = dict(os.environ)

    def run(command: list[str]) -> tuple[int, str]:
        try:
            done = subprocess.run(command, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, text=True, timeout=120)
        except FileNotFoundError:
            return 127, "command not found: %s" % command[0]
        except PermissionError:
            return 126, "permission denied: %s" % command[0]
        except subprocess.TimeoutExpired:
            return 124, "timed out: %s" % " ".join(command[:2])
        return done.returncode, done.stdout

    return Machine(env=env, repository=REPOSITORY, run=run)


def main() -> int:
    missing = check_all(real_machine())
    if not missing:
        print("setup check passed")
        return 0
    for each in missing:
        print("missing: %s (found: %s)" % (each.part, each.found))
        print("  fix: %s" % each.fix)
    print("setup check FAILED: %d part%s missing" % (len(missing), "" if len(missing) == 1 else "s"))
    return 1


if __name__ == "__main__":
    sys.exit(main())
