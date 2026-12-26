"""The floor under each creature of the hidden caves, from the client's cave models."""

import sys
from typing import NamedTuple

HEADER = "event\tunit\tx\tz\tfloor\tmodel\treached\n"


class Creature(NamedTuple):
    """One creature of a cave's event: its event and number, its world, its cave's arrival place and its place."""

    event: int
    unit: int
    world: int
    arrival: tuple[float, float, float]
    x: float
    y: float
    z: float


def listed(client, creatures: list[Creature], assets: dict[int, str]) -> str:
    """The list's text for the creatures."""
    return HEADER


def main() -> int:
    return 2


if __name__ == "__main__":
    sys.exit(main())
