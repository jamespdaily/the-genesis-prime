"""The cave floor list (cave_floors.py) over files the test builds, in the client's formats."""

import struct
import sys
import unittest
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(REPOSITORY / ".claude" / "skills" / "decoding-the-client" / "scripts"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "setup"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "data"))

import cave_floors  # noqa: E402
import extract_tables  # noqa: E402
from dungeon_scan import SOLID, Mesh  # noqa: E402
from test_dungeon_scan import area_file, client_of, model_file, square  # noqa: E402


def quad(a, b, c, d) -> Mesh:
    """Two triangles over four corners in turn."""
    return [a, b, c, d], [0, 2, 1, 0, 3, 2]


def level(x0: float, x1: float, y0: float, y1: float | None = None) -> Mesh:
    """A surface from x0 to x1 and z -4 to 4 that faces up, at height y0, or rising from y0 to y1 along x."""
    y1 = y0 if y1 is None else y1
    return quad((x0, y0, -4.0), (x1, y1, -4.0), (x1, y1, 4.0), (x0, y0, 4.0))


def underside(x0: float, x1: float, y: float) -> Mesh:
    """A level surface that faces down."""
    vertices, indices = level(x0, x1, y)
    return vertices, indices[::-1]


def wall(x: float) -> Mesh:
    return quad((x, 0.0, -4.0), (x, 4.0, -4.0), (x, 4.0, 4.0), (x, 0.0, 4.0))


def doorway(x: float, low: float, high: float) -> list[Mesh]:
    """A wall across the floor with a gap from z = low to z = high."""
    return [
        quad((x, 0.0, start), (x, 4.0, start), (x, 4.0, end), (x, 0.0, end))
        for start, end in ((-4.0, low), (high, 4.0))
    ]


def box(half: float, low: float, high: float) -> Mesh:
    """The top and the underside of a rock of side 2 * half."""
    top, under = square(half, high), square(half, low)
    return top[0] + under[0], top[1] + [4 + index for index in under[1][::-1]]


def structure_file(*meshes: Mesh) -> bytes:
    """A structure file holding the meshes' triangles, each one a player is stopped by (flags 0x2)."""
    vertices: list[tuple[float, float, float]] = []
    indices: list[int] = []
    for more, order in meshes:
        indices += [len(vertices) + index for index in order]
        vertices += more
    points = b"".join(struct.pack("<3f", *vertex) for vertex in vertices)
    order = struct.pack("<%dI" % len(indices), *indices)
    flags = struct.pack("<%dH" % (len(indices) // 3), *[SOLID] * (len(indices) // 3))
    header = bytearray(0x1B0)
    header[:4] = b"FEDS"
    struct.pack_into(
        "<8Q", header, 0x38, len(vertices), 0, 0, 0, len(indices), len(points), len(indices) // 3, len(points + order)
    )
    return bytes(header) + points + order + flags


def cave(*room: Mesh, props=(), layout: int = 0) -> dict[str, bytes]:
    """One world: the room, a structure, at the origin, and the props (model name, mesh, x) placed in it."""
    rows = [(1, "art\\cave.dgn" if layout else "art\\cave.i3", 100, 1.0, (0.0, 0.0, 0.0))]
    rows += [(2 + n, "art\\%s.m3" % name, 101 + n, 1.0, (x, 0.0, 0.0)) for n, (name, _, x) in enumerate(props)]
    area = bytearray(area_file(rows))
    if layout:
        # The first row's layout number: the file's 16 bytes, the count, then the row's byte 96.
        struct.pack_into("<I", area, 16 + 4 + 96, layout)
    files = {"map/test/test.4040.area": bytes(area), "art/cave.sector.i3": structure_file(*room)}
    for name, mesh, _ in props:
        files["art/%s.m3" % name] = model_file([mesh])
    return files


def row_of(files: dict[str, bytes], x: float, y: float) -> list[str]:
    """The floor, model and reached columns of a creature at (x, y, 0) of a cave a player arrives in at (0, 1, 0)."""
    creature = cave_floors.Creature(262, 1, 9, (0.0, 1.0, 0.0), x, y, 0.0)
    text = cave_floors.listed(client_of(files), [creature], {9: "Map\\Test"})
    return text.splitlines()[1].split("\t")[4:]


class CaveFloors(unittest.TestCase):
    def test_a_walk_stops_at_a_wall_a_steep_slope_a_step_and_a_low_roof(self):
        floor = level(-4.0, 16.0, 0.0)
        for name, room, at, reached in [
            ("open floor", [floor], (12.0, 0.0), "yes"),
            ("a wall", [floor, wall(6.7)], (12.0, 0.0), "no"),
            ("a steep slope", [level(-4.0, 6.0, 0.0), level(6.0, 9.0, 0.0, 6.0), level(9.0, 16.0, 6.0)], (12.0, 6.0), "no"),
            ("a gentle slope", [level(-4.0, 6.0, 0.0), level(6.0, 12.0, 0.0, 3.0), level(12.0, 16.0, 3.0)], (14.0, 3.0), "yes"),
            ("a ledge higher than a jump", [level(-4.0, 6.7, 0.0), level(6.7, 16.0, 2.7)], (12.0, 2.7), "no"),
            ("a ledge a jump clears", [level(-4.0, 6.7, 0.0), level(6.7, 16.0, 2.4)], (12.0, 2.4), "yes"),
            ("a low roof", [floor, underside(5.0, 9.0, 1.2)], (12.0, 0.0), "no"),
            ("a narrow gap", [floor, *doorway(7.1, 0.6, 0.9)], (12.0, 0.0), "yes"),
        ]:
            with self.subTest(name):
                self.assertEqual(row_of(cave(*room), *at), ["%.2f" % at[1], "cave.sector.i3", reached])

    def test_the_list_gives_each_creature_its_floor_and_whether_a_walk_reaches_it(self):
        floor = level(-4.0, 16.0, 0.0)
        for name, files, expected in [
            ("on the room's floor", cave(floor), ["0.00", "cave.sector.i3", "yes"]),
            ("on a low prop", cave(floor, props=[("low", square(2.0, 1.5), 6.0)]), ["1.50", "low.m3", "yes"]),
            ("inside a rock", cave(floor, props=[("rock", box(2.0, -1.0, 6.0), 6.0)]), ["none", "none", "no"]),
            ("behind a wall", cave(floor, wall(3.7)), ["0.00", "cave.sector.i3", "no"]),
            ("a building with no layout", cave(floor, layout=0xFFFFFFFF), ["0.00", "cave.sector.i3", "yes"]),
        ]:
            with self.subTest(name):
                self.assertEqual(row_of(files, 6.0, 0.0), expected)

        with self.subTest("a missing model is refused"):
            files = cave(floor, props=[("gone", square(2.0, 1.0), 6.0)])
            del files["art/gone.m3"]
            with self.assertRaisesRegex(extract_tables.Corrupt, "art/gone.m3"):
                row_of(files, 6.0, 0.0)


if __name__ == "__main__":
    unittest.main()
