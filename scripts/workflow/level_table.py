"""Plays test bots toward level 50 and holds each run to the kept table of how far each gets.

    GENESIS_WORLD_DATA=<folder> scripts/workflow/with_env \\
        python3.13 -I scripts/workflow/level_table.py [--row NAME]... [--start START]... [--keep]

The kept file (test/fixture/level_table/kept.tsv) is also the list of runs: 12 characters, each
from a new character (`new`) and made ready at the level each stretch of its side starts at. Every
line is played unless `--row "Medic Exile"` or `--start new|6|14|...` choose a part; both may be
given more than once. Each run is one `tools/route_world`, two at a time, each through
scripts/workflow/test_place.py and with_env. GENESIS_WORLD_DATA names the world database folder
and GENESIS_JABBITHOLE_DIR the retail record; with_env also reads them from the machine's settings.

A run is short when it ends more than half a level below its kept line, or the kept line says done
and the run is not. A short run is played once more with other dice (GENESIS_TEST_SEED_SALT, with
`again` added). Both short is a drop. The better of the two goes in the table. Half a level and
two runs are a guess from earlier runs of one start, not a measurement.

A result lies in ~/.genesis-prime/level-table/<commit>/, one file a run, renamed into place when
the run ends, beside the run's report (`.log`). The same command plays only what has no result; a
run that was broken off starts again. A salt or a `--minutes` other than 300 has a folder of its own.

`--keep` writes a line not played before, and a better one, into the kept file; it never lowers a
line. A lower line is an edit by hand, with its reason.

Status: 0 no drop, 1 a drop, 2 a run that gave no result or a refusal. It refuses a missing data
folder, changed tracked files (the results are named by the commit; the kept file may differ) and
`--keep` with `--minutes`.

Nothing starts this command by itself, and no part of CI plays its runs.

Columns of a kept line, with a tab between two: character, CharacterCreation id, start, zone, then
`not played`, or level, done, XP short of 50, quests, deaths, share of XP from kills in percent,
minutes, commit and what stopped the run. The level of a run from new is the one with no stand-in.
"""

import argparse
import os
import re
import shlex
import signal
import subprocess
import sys
import threading
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, replace
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent.parent
KEPT = "test/fixture/level_table/kept.tsv"
# The client's XpPerLevel rows as the repository keeps them: `minXpForLevel` of each level.
XP_PER_LEVEL = "test/fixture/client_tables/XpPerLevel.tsv"
NEW = "new"
NOT_PLAYED = "not played"
TOP_LEVEL = 50
# Hundredths of a level a run may end below its kept line: a guess.
MARGIN = 50
MINUTES = 300
AT_ONCE = 2
# test_place.py's status for a run that found no place in time and did not start.
NO_ROOM = 75
DATA_FOLDERS = {"GENESIS_WORLD_DATA": "world database", "GENESIS_JABBITHOLE_DIR": "retail record"}
SALT = "GENESIS_TEST_SEED_SALT"


@dataclass(frozen=True)
class Figures:
    """What one run came to; `level` is in hundredths of a level."""

    level: int
    done: bool
    xp_short: int
    quests: int
    deaths: int
    kill_share: int
    minutes: int
    commit: str
    stop: str


@dataclass(frozen=True)
class Run:
    """One line of the kept table: a character, its start and what it is held to."""

    character: str
    creation: int
    start: str
    zone: str
    figures: Figures | None

    @property
    def key(self) -> tuple[int, str]:
        return (self.creation, self.start)

    @property
    def name(self) -> str:
        return f"{self.character} from {self.start}"


@dataclass(frozen=True)
class Outcome:
    """What playing a run gave: its figures, none for a run with no result, and whether it dropped."""

    figures: Figures | None
    dropped: bool = False
    log: Path | None = None


class Refused(Exception):
    """Why the command does not start."""


def level_floors() -> dict[int, int]:
    """The least experience of each level."""
    header, *rows = (REPOSITORY / XP_PER_LEVEL).read_text().splitlines()
    columns = header.split("\t")
    level, least = columns.index("ID"), columns.index("minXpForLevel")
    return {int(cells[level]): int(cells[least]) for cells in (row.split("\t") for row in rows)}


def hundredths(text: str) -> int:
    whole, part = text.split(".")
    return int(whole) * 100 + int(part)


def written(run: Run) -> str:
    """The run as its line of the kept file."""
    head = [run.character, str(run.creation), run.start, run.zone]
    held = run.figures
    if held is None:
        return "\t".join([*head, NOT_PLAYED])
    return "\t".join(
        [
            *head,
            f"{held.level // 100}.{held.level % 100:02d}",
            "yes" if held.done else "no",
            str(held.xp_short),
            str(held.quests),
            str(held.deaths),
            str(held.kill_share),
            str(held.minutes),
            held.commit,
            held.stop,
        ]
    )


def read_kept(line: str) -> Run:
    """The run of one line of the kept file."""
    character, creation, start, zone, *held = line.split("\t")
    if held == [NOT_PLAYED]:
        return Run(character, int(creation), start, zone, None)
    level, done, xp_short, quests, deaths, kill_share, minutes, commit, stop = held
    figures = Figures(
        level=hundredths(level),
        done=done == "yes",
        xp_short=int(xp_short),
        quests=int(quests),
        deaths=int(deaths),
        kill_share=int(kill_share),
        minutes=int(minutes),
        commit=commit,
        stop=stop,
    )
    return Run(character, int(creation), start, zone, figures)


def read_result(line: str, start: str, commit: str) -> Figures:
    """The figures of the line `tools/route_world` wrote (`bots/route_bot/report.result_line`).

    A run from new is held to its level with no stand-in, and is done only when that is the top."""
    unaided, reached, done, xp_short, quests, deaths, kill_share, minutes, stop = line.rstrip("\n").split("\t")
    level = hundredths(unaided if start == NEW else reached)
    return Figures(
        level=level,
        done=level == TOP_LEVEL * 100 if start == NEW else done == "yes",
        xp_short=int(xp_short),
        quests=int(quests),
        deaths=int(deaths),
        kill_share=int(kill_share),
        minutes=int(minutes),
        commit=commit,
        stop=stop,
    )


def rank(figures: Figures) -> tuple[bool, int]:
    """The order of two runs of one line: a done one is above every other."""
    return (figures.done, figures.level)


def is_short(kept: Figures | None, new: Figures) -> bool:
    if kept is None or new.done:
        return False
    return kept.done or kept.level - new.level > MARGIN


def level_words(figures: Figures) -> str:
    """The level as the table shows it: cut, not rounded, to a tenth."""
    return f"{figures.level // 100}.{figures.level % 100 // 10}"


def cell(figures: Figures | None, was: Figures | None) -> str:
    if figures is None:
        return "·"
    words = "done" if figures.done else level_words(figures)
    if was is None:
        return words
    return f"{words} was {'done' if was.done else level_words(was)} DROP"


def xp_still(stretches: list[Run], floors: dict[int, int]) -> int:
    """How much experience the stretches together fell short of their ends: a stretch ends where
    the next begins, the last at the top level, and one not played counts whole."""
    starts = sorted(int(run.start) for run in stretches)
    short = 0
    for run in stretches:
        start = int(run.start)
        end = floors[min((other for other in starts if other > start), default=TOP_LEVEL)]
        if run.figures is None:
            short += end - floors[start]
        elif not run.figures.done:
            short += max(0, end - (floors[TOP_LEVEL] - run.figures.xp_short))
    return short


def table(runs: list[Run], floors: dict[int, int], was: dict[tuple[int, str], Figures] | None = None) -> list[str]:
    """One line for each character, then one for each run that is not done. `was` holds the kept
    figures of the runs that dropped."""
    was = was or {}
    characters: dict[str, list[Run]] = {}
    for run in runs:
        characters.setdefault(run.character, []).append(run)
    starts = sorted({int(run.start) for run in runs if run.start != NEW})
    widths = [12] + [7] * (len(starts) - 1) + [11]
    named = max([18] + [len(name) + 2 for name in characters])

    def row(name: str, cells: list[str], last: str) -> str:
        padded = [(words + " ").ljust(width) for words, width in zip(cells, widths)]
        return name.ljust(named) + padded[0] + "| " + "".join(padded[1:]) + "| " + last

    lines = [
        " " * named + "no stand-in".ljust(12) + "| " + "made ready at the level (a stand-in)".ljust(sum(widths[1:])) + "| XP still",
        row("", ["from new", *map(str, starts)], "to prove"),
    ]
    for name, of in characters.items():
        held = {run.start: run for run in of}
        cells = [
            cell(held[start].figures, was.get(held[start].key)) if start in held else ""
            for start in [NEW, *map(str, starts)]
        ]
        lines.append(row(name, cells, f"{xp_still([run for run in of if run.start != NEW], floors):,}"))
    for run in runs:
        held_to = run.figures
        if held_to is not None and not held_to.done:
            lines.append(
                f"{run.name}: level {level_words(held_to)}, {held_to.xp_short:,} XP short of {TOP_LEVEL}, "
                f"{held_to.quests} quests, {held_to.deaths} deaths, {held_to.kill_share}% of XP from kills, "
                f"{held_to.minutes} min, commit {held_to.commit}, {held_to.stop}"
            )
    return lines


class Player:
    """Plays runs of one build into one results folder, and stops its children with itself."""

    def __init__(self, repo: Path, folder: Path, command: list[str], minutes: int, commit: str):
        self.repo = repo
        self.folder = folder
        self.command = command
        self.minutes = minutes
        self.commit = commit
        self.salt = os.environ.get(SALT, "")
        # Re-entered when a signal arrives while the main thread starts the build.
        self.lock = threading.RLock()
        self.children: set[subprocess.Popen] = set()
        self.stopping = False

    def stop(self, *_):
        with self.lock:
            self.stopping = True
            for child in self.children:
                child.terminate()
        sys.exit(2)

    def child(self, command: list[str], salt: str, log: Path) -> int | None:
        """The status of the command once it ran, or None when this player is stopping."""
        env = {"GENESIS_TEST_WAIT_SECONDS": "7200", **os.environ, SALT: salt}
        status = NO_ROOM
        while status == NO_ROOM:
            with self.lock:
                if self.stopping:
                    return None
                with log.open("wb") as out:
                    child = subprocess.Popen(command, cwd=self.repo, env=env, stdout=out, stderr=subprocess.STDOUT)
                self.children.add(child)
            status = child.wait()
            with self.lock:
                self.children.discard(child)
        return status

    def result(self, run: Run, again: bool) -> tuple[Figures | None, Path]:
        """The figures of one play of the run, from its file or by playing it, and its log."""
        name = f"{run.creation}_{run.start}" + ("_again" if again else "")
        final, part, log = (self.folder / f"{name}.{kind}" for kind in ("tsv", "part", "log"))
        if final.exists():
            return read_result(final.read_text(), run.start, self.commit), log
        part.unlink(missing_ok=True)
        leg = [] if run.start == NEW else ["--leg", run.zone, "--level", run.start]
        args = ["--creation", str(run.creation), *leg, "--minutes", str(self.minutes), "--result", str(part)]
        salt = "-".join(filter(None, [self.salt, "again"])) if again else self.salt
        print(f"playing {run.name}{' again' if again else ''}, report in {log}", flush=True)
        if self.child([*self.command, *args], salt, log) != 0 or not part.exists():
            return None, log
        try:
            figures = read_result(part.read_text(), run.start, self.commit)
        except ValueError:
            return None, log
        os.replace(part, final)
        return figures, log

    def play(self, run: Run) -> Outcome:
        first, log = self.result(run, again=False)
        if first is None:
            return Outcome(None, log=log)
        if not is_short(run.figures, first):
            return Outcome(first)
        second, log = self.result(run, again=True)
        if second is None:
            return Outcome(None, log=log)
        better = max(first, second, key=rank)
        return Outcome(better, dropped=is_short(run.figures, better))


def git(repo: Path, *args: str) -> str:
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, check=True).stdout.strip()


def arguments(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--row", action="append", help="a character, as the kept file names it")
    parser.add_argument("--start", action="append", help="new, or the level a stretch starts at")
    parser.add_argument("--keep", action="store_true", help="write new and better lines to the kept file")
    parser.add_argument("--minutes", type=int, default=MINUTES, help="the limit of each run")
    parser.add_argument("--repo", type=Path, default=REPOSITORY, help="the build that plays")
    parser.add_argument("--kept", type=Path, help="the kept file")
    parser.add_argument("--results", type=Path, default=Path.home() / ".genesis-prime" / "level-table")
    parser.add_argument("--command", help="what plays a run, in place of tools/route_world")
    return parser.parse_args(argv)


def chosen_runs(runs: list[Run], rows: list[str] | None, starts: list[str] | None) -> list[Run]:
    for asked, known in ((rows, {run.character for run in runs}), (starts, {run.start for run in runs})):
        if unknown := set(asked or []) - known:
            raise Refused(f"the kept file has no {', '.join(sorted(unknown))}")
    chosen = [
        run for run in runs if (not rows or run.character in rows) and (not starts or run.start in starts)
    ]
    if not chosen:
        raise Refused("no line of the kept file is chosen")
    return chosen


def results_folder(asked: argparse.Namespace, kept: Path, commit: str) -> Path:
    """The folder of this build's results, refusing a start that could mix builds or figures."""
    for variable, holds in DATA_FOLDERS.items():
        if not os.path.isdir(os.environ.get(variable, "")):
            raise Refused(f"{variable} names no folder: set it to the folder of the {holds}")
    paths = ["."]
    if kept.resolve().is_relative_to(asked.repo.resolve()):
        paths.append(f":(exclude){kept.resolve().relative_to(asked.repo.resolve())}")
    if git(asked.repo, "status", "--porcelain", "--untracked-files=no", "--", *paths):
        raise Refused("tracked files are changed: the results are named by the commit, so commit them first")
    if asked.keep and asked.minutes != MINUTES:
        raise Refused(f"--keep takes runs of {MINUTES} minutes only: a shorter run is not the line's figure")
    salt = os.environ.get(SALT, "")
    if not re.fullmatch(r"[A-Za-z0-9_-]*", salt):
        raise Refused(f"{SALT} may hold letters, digits, - and _ only: it names the results folder")
    name = commit
    if salt:
        name += f"_salt_{salt}"
    if asked.minutes != MINUTES:
        name += f"_{asked.minutes}min"
    return asked.results / name


def main(argv: list[str]) -> int:
    asked = arguments(argv)
    kept = asked.kept or asked.repo / KEPT
    runs = [read_kept(line) for line in kept.read_text().splitlines() if line]
    try:
        chosen = chosen_runs(runs, asked.row, asked.start)
        commit = git(asked.repo, "rev-parse", "--short=12", "HEAD")
        folder = results_folder(asked, kept, commit)
    except Refused as refused:
        print(f"level_table: {refused}", file=sys.stderr)
        return 2
    folder.mkdir(parents=True, exist_ok=True)
    through = [
        sys.executable,
        "-I",
        str(asked.repo / "scripts/workflow/test_place.py"),
        str(asked.repo / "scripts/workflow/with_env"),
    ]
    command = shlex.split(asked.command) if asked.command else [*through, "gleam", "run", "-m", "tools/route_world", "--"]
    player = Player(asked.repo, folder, command, asked.minutes, commit)
    for stop in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(stop, player.stop)
    # Built once, so that two runs never compile into one folder at the same time.
    if not asked.command and player.child([*through, "gleam", "build"], player.salt, folder / "build.log") != 0:
        print(f"level_table: the build failed, see {folder / 'build.log'}", file=sys.stderr)
        return 2
    with ThreadPoolExecutor(AT_ONCE) as pool:
        outcomes = dict(zip((run.key for run in chosen), pool.map(player.play, chosen)))

    played = {key: outcome.figures for key, outcome in outcomes.items() if outcome.figures}
    shown = [replace(run, figures=played.get(run.key, run.figures)) for run in runs]
    was = {run.key: run.figures for run in runs if run.key in outcomes and outcomes[run.key].dropped}
    print("\n".join(table(shown, level_floors(), was)))
    missing = [run for run in chosen if outcomes[run.key].figures is None]
    for run in missing:
        print(f"{run.name}: no result, see {outcomes[run.key].log}")
    if asked.keep:
        keep(kept, runs, played)
    if was:
        return 1
    return 2 if missing else 0


def keep(kept: Path, runs: list[Run], played: dict[tuple[int, str], Figures]):
    """Writes each line played for the first time, or better than its line, into the kept file."""
    lines = []
    for run in runs:
        new = played.get(run.key)
        if new and (run.figures is None or rank(new) > rank(run.figures)):
            run = replace(run, figures=new)
        lines.append(written(run))
    beside = kept.with_name(kept.name + ".part")
    beside.write_text("".join(line + "\n" for line in lines))
    os.replace(beside, kept)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
