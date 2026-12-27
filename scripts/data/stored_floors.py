"""The floor under each stored creature of a walked world, from the client's files, and whether a walk from the
world's arrival place reaches it."""

import dungeon_scan
from typing import NamedTuple

HEADER = "world\tspawn\tx\tz\tground\tfloor\tmodel\treached\n"


class Stored(NamedTuple):
    """One stored creature: its spawn's id and its place."""

    spawn: int
    x: float
    y: float
    z: float


def listed(client: dungeon_scan.Client, world: int, asset: str, arrival: tuple, creatures: list[Stored]) -> str:
    """The list's rows for one world's creatures."""
    return HEADER
