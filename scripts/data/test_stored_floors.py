"""The floors of a walked world's stored creatures (stored_floors.py) over files the test builds, in the client's
formats."""

import sys
import unittest
from pathlib import Path
from unittest import mock

REPOSITORY = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(REPOSITORY / ".claude" / "skills" / "decoding-the-client" / "scripts"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "setup"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "data"))

import dungeon_scan  # noqa: E402
import stored_floors  # noqa: E402
from test_cave_floors import cave, level, wall  # noqa: E402
from test_dungeon_scan import client_of, square  # noqa: E402

ARRIVAL = (0.0, 1.0, 0.0)


def rows(files: dict[str, bytes], x: float, y: float) -> list[list[str]]:
    """The ground, floor, model and reached columns of a creature at (x, y, 0) of a world a player arrives in at
    (0, 1, 0)."""
    creature = stored_floors.Stored(7, x, y, 0.0)
    text = stored_floors.listed(client_of(files), 9, "Map\\Test", ARRIVAL, [creature])
    return [line.split("\t")[4:] for line in text.splitlines()[1:]]


class StoredFloors(unittest.TestCase):
    def test_each_stored_creature_has_its_floor_and_whether_a_walk_through_the_iris_doors_reaches_it(self):
        floor = level(-4.0, 16.0, 0.0)
        # A wall as a door prop's shut shape: the iris door opens in the run, so the walk goes through it.
        iris = [("prp_door_iriseldanmicro_000", wall(0.0), 3.7)]
        other = [("prp_door_osun_a_000", wall(0.0), 3.7)]
        for name, files, at, expected in [
            ("on the room's floor", cave(floor), (6.0, 0.0), ["none", "0.00", "cave.sector.i3", "yes"]),
            ("past an iris door", cave(floor, props=iris), (6.0, 0.0), ["none", "0.00", "cave.sector.i3", "yes"]),
            ("past another door", cave(floor, props=other), (6.0, 0.0), ["none", "0.00", "cave.sector.i3", "no"]),
            (
                "on a rock with no room under it",
                cave(floor, props=[("rock", square(2.0, 2.4), 18.0)]),
                (18.0, 2.4),
                ["none", "2.40", "rock.m3", "yes"],
            ),
        ]:
            with self.subTest(name):
                self.assertEqual(rows(files, *at), [expected])

        with self.subTest("the ground is a floor"):
            # The ground here has no end, so the walk goes only a little way.
            with mock.patch.object(dungeon_scan.Scene, "ground_at", lambda self, x, z: -0.5), mock.patch.object(stored_floors, "FAR", 20.0):
                self.assertEqual(rows(cave(level(-4.0, -3.0, -40.0)), 6.0, -0.5), [["-0.50", "-0.50", "ground", "yes"]])


if __name__ == "__main__":
    unittest.main()
