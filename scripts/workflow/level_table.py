"""The table of how far each character plays from level 1 to 50."""

import sys
from dataclasses import dataclass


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


def level_floors() -> dict[int, int]:
    return {}


def written(run: Run) -> str:
    return ""


def is_short(kept: Figures | None, new: Figures) -> bool:
    raise NotImplementedError


def table(runs: list[Run], floors: dict[int, int]) -> list[str]:
    raise NotImplementedError


def main() -> int:
    return 0


if __name__ == "__main__":
    sys.exit(main())
