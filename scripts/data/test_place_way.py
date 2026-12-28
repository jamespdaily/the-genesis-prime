"""The walk of an imported place (place_way.py) over files the test builds, in the client's formats."""

import sys
import unittest
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(REPOSITORY / ".claude" / "skills" / "decoding-the-client" / "scripts"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "setup"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "data"))

import place_way  # noqa: E402
from test_cave_floors import cave, doorway, level, quad  # noqa: E402
from test_dungeon_scan import client_of  # noqa: E402


def wall(x: float, low: float, high: float):
    return quad((x, 0.0, low), (x, 4.0, low), (x, 4.0, high), (x, 0.0, high))


# A door's shut shape, across a gap from z = -1 to z = 1.
SHUT = quad((0.0, 0.0, -1.0), (0.0, 4.0, -1.0), (0.0, 4.0, 1.0), (0.0, 0.0, 1.0))
DOOR = 101


START = ["the start", 0.0, 1.0, 0.0]
# A teleport whose place has no floor anywhere under it.
AIR = ["teleport WorldLocation2 7", 6.0, 1.0, 40.0]


def said(room, claimed: list[int], starts=(START,)) -> str:
    """The lines for a player who lands at x = 0 and a goal's creature at x = 10, a door at x = 5."""
    files = cave(*room, props=[("prp_door_test", SHUT, 5.0)])
    request = {
        "door_words": ["door"],
        "claimed": claimed,
        "held": [],
        "starts": list(starts),
        "stands": [[312, "the boss", 10.0, 0.0, 0.0, 0.0]],
    }
    return "\n".join(place_way.lines(client_of(files), "Map\\Test", request))


class PlaceWay(unittest.TestCase):
    def test_a_door_bars_the_way_only_when_no_other_way_leads_round(self):
        floor = level(-2.0, 14.0, 0.0)
        only_way = [floor, *doorway(5.0, -1.0, 1.0)]
        shut = said(only_way, [])
        self.assertIn("0 of 1 goal stands reached", shut)
        self.assertIn("bars the way to goal 312, the boss", shut)

        # A second gap in the same wall, from z = 2 to z = 3.5.
        round_about = [
            floor,
            quad((5.0, 0.0, -4.0), (5.0, 4.0, -4.0), (5.0, 4.0, -1.0), (5.0, 0.0, -1.0)),
            quad((5.0, 0.0, 1.0), (5.0, 4.0, 1.0), (5.0, 4.0, 2.0), (5.0, 0.0, 2.0)),
            quad((5.0, 0.0, 3.5), (5.0, 4.0, 3.5), (5.0, 4.0, 4.0), (5.0, 0.0, 4.0)),
        ]
        other = said(round_about, [])
        self.assertIn("1 of 1 goal stands reached", other)
        self.assertIn("not on the way", other)
        self.assertNotIn("bars the way", other)

        # A door with a row of its own opens in the run.
        opened = said(only_way, [DOOR])
        self.assertIn("1 of 1 goal stands reached", opened)
        self.assertIn("1 claimed; 0 more are shut and solid", opened)

        # A start with no floor under it is named, and no door is called clear of a part that was not walked.
        partly = said(round_about, [], [START, AIR])
        self.assertIn("1 of 1 goal stands reached", partly)
        self.assertIn("no walk from teleport WorldLocation2 7, which has no floor under it", partly)
        self.assertIn("not on the way walked", partly)
        with self.assertRaisesRegex(place_way.Refused, "no floor under the start .*teleport WorldLocation2 7"):
            said(only_way, [], [AIR])

        # Behind a first door two more stand side by side: none opens the way alone, and one of the two must.
        files = cave(
            *[floor, *doorway(5.0, -1.0, 1.0), wall(9.0, -4.0, -3.0), wall(9.0, -1.0, 1.0), wall(9.0, 3.0, 4.0)],
            props=[
                ("prp_door_a", SHUT, 5.0),
                ("prp_door_b", wall(0.0, -3.0, -1.0), 9.0),
                ("prp_door_c", wall(0.0, 1.0, 3.0), 9.0),
            ],
        )
        stands = [[312, "the boss", 12.0, 0.0, 0.0, 0.0]]
        request = {"door_words": ["door"], "claimed": [], "held": [], "starts": [START], "stands": stands}
        pair = place_way.lines(client_of(files), "Map\\Test", request)
        self.assertEqual(2, sum(line.endswith("not on the way by itself") for line in pair), pair)


if __name__ == "__main__":
    unittest.main()
