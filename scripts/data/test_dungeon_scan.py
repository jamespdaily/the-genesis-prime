"""The dungeon scan (dungeon_scan.py) over files the test builds, in the client's formats."""

import contextlib
import io
import struct
import sys
import unittest
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(REPOSITORY / ".claude" / "skills" / "decoding-the-client" / "scripts"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "setup"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "data"))

import dungeon_scan  # noqa: E402
import extract_tables  # noqa: E402

UPRIGHT = (0.0, 0.0, 0.0, 1.0)


def wide(text: str) -> bytes:
    return (text + "\0").encode("utf-16-le")


def area_file(rows: list[tuple[int, str, int, float, tuple[float, float, float]]]) -> bytes:
    """An area file holding one 'PROp' record of (key, model, prop id, scale, place) rows with no parent."""
    names = b""
    packed = b""
    for key, model, prop_id, scale, place in rows:
        row = bytearray(104)
        struct.pack_into("<II", row, 0, key, 0)
        struct.pack_into("<I", row, 20, 4 + 104 * len(rows) + len(names))
        struct.pack_into("<8f", row, 28, scale, *UPRIGHT, *place)
        struct.pack_into("<II", row, 92, prop_id, 0)
        names += wide(model)
        packed += bytes(row)
    body = struct.pack("<I", len(rows)) + packed + names
    return b"aera" + struct.pack("<I", 0) + struct.pack("<II", 0x50524F70, len(body)) + body


def layout_file(rows: list[tuple[int, str, float, tuple[float, float, float]]]) -> bytes:
    """A layout of (row id, model, scale, place) rows."""
    names = b""
    packed = b""
    for row_id, model, scale, place in rows:
        row = bytearray(128)
        struct.pack_into("<I", row, 0, row_id)
        struct.pack_into("<Q", row, 16, len(names))
        struct.pack_into("<f", row, 48, scale)
        struct.pack_into("<3f", row, 64, *place)
        struct.pack_into("<4f", row, 80, *UPRIGHT)
        names += wide(model)
        packed += bytes(row)
    header = bytearray(48)
    struct.pack_into("<I", header, 8, len(rows))
    return bytes(header) + packed + names


def square(half: float, height: float) -> tuple[list[tuple[float, float, float]], list[int]]:
    """A level square of side 2 * half at the height, as two triangles."""
    corners = [(-half, height, -half), (half, height, -half), (half, height, half), (-half, height, half)]
    return corners, [0, 2, 1, 0, 3, 2]


def model_file(shapes: list[tuple[list[tuple[float, float, float]], list[int]]], idle: int | None = None) -> bytes:
    """A model file holding the collision shapes, and the number of the idle animation's shape when one is given."""
    rows = b""
    data = b""
    for vertices, indices in shapes:
        row = bytearray(64)
        vertex_at = len(data)
        data += b"".join(struct.pack("<3f", *vertex) for vertex in vertices)
        index_at = len(data)
        data += struct.pack("<%dI" % len(indices), *indices)
        struct.pack_into("<4Q", row, 16, len(vertices), vertex_at, len(indices), index_at)
        rows += bytes(row)
    header = bytearray(0x630)
    header[:4] = b"LDOM"
    struct.pack_into("<QQ", header, 0x490, len(shapes), 0)
    names = b"" if idle is None else struct.pack("<HH", 1118, idle)
    struct.pack_into("<QQ", header, 0x4A0, len(names) // 4, len(rows + data))
    return bytes(header) + rows + data + names


def client_of(files: dict[str, bytes]) -> dungeon_scan.Client:
    """A client that holds these files."""
    entries = {path: extract_tables.IndexedFile(path, 0, 0, 0, b"") for path in files}

    def read(wanted):
        return [(path, files[path]) for path in wanted]

    return dungeon_scan.Client(entries, read)


def files() -> dict[str, bytes]:
    """One world: a two-shape door placed by the map, a one-shape rock, and a layout, placed twice as large, that
    holds a two-shape vine."""
    return {
        "map/test/test.4040.area": area_file(
            [
                (1, "art\\door.m3", 500, 1.0, (10.0, 0.0, 20.0)),
                (2, "art\\rock.m3", 501, 1.0, (30.0, 0.0, 20.0)),
                (3, "art\\room.dgn", 502, 2.0, (100.0, 5.0, 100.0)),
            ]
        ),
        "art/room.0.dgn": layout_file([(7, "art\\vine.m3", 1.5, (3.0, 1.0, 4.0))]),
        "art/door.m3": model_file([square(2.0, 1.0), square(2.0, 4.0)]),
        "art/rock.m3": model_file([square(2.0, 2.0)]),
        "art/vine.m3": model_file([square(1.0, 1.0), square(1.0, 3.0)]),
    }


def structure_file(*meshes: dungeon_scan.Mesh, flags: list[int] | None = None) -> bytes:
    """A structure file holding the meshes' triangles, with one `flags` value each: by default each is one a
    player is stopped by (flags 0x2)."""
    vertices: list[tuple[float, float, float]] = []
    indices: list[int] = []
    for more, order in meshes:
        indices += [len(vertices) + index for index in order]
        vertices += more
    if flags is None:
        flags = [dungeon_scan.SOLID] * (len(indices) // 3)
    points = b"".join(struct.pack("<3f", *vertex) for vertex in vertices)
    order = struct.pack("<%dI" % len(indices), *indices)
    header = bytearray(0x1B0)
    header[:4] = b"FEDS"
    struct.pack_into(
        "<8Q", header, 0x38, len(vertices), 0, 0, 0, len(indices), len(points), len(flags), len(points + order)
    )
    return bytes(header) + points + order + struct.pack("<%dH" % len(flags), *flags)


class DungeonScan(unittest.TestCase):
    def test_the_scan_lists_every_prop_whose_model_can_open(self):
        text = dungeon_scan.listed(client_of(files()), {9: "Map\\Test"})
        # The layout's prop is scaled 1.5 by its row and 2 by the prop that places the layout.
        self.assertEqual(
            text,
            "world\tprop\tmodel\tx\ty\tz\n"
            "9\t500\tdoor.m3\t10.00\t0.00\t20.00\n"
            "9\t%d\tvine.m3\t106.00\t7.00\t108.00\n" % ((7 << 32) | 502),
        )

        unreadable = files()
        unreadable["art/rock.m3"] = b"not a model"
        with self.assertRaisesRegex(extract_tables.Corrupt, "art/rock.m3"):
            dungeon_scan.listed(client_of(unreadable), {9: "Map\\Test"})

        # The vine's shut shape is a square of side 2 at height 1: scaled by 3 it is 6 wide, at 7 + 3.
        scene = dungeon_scan.Scene(client_of(files()), "Map\\Test")
        self.assertEqual(scene.floors(108.5, 108.0), [(10.0, "art/vine.m3")])
        self.assertEqual(scene.floors(109.5, 108.0), [])
        self.assertEqual(scene.floors(10.0, 20.0), [(1.0, "art/door.m3")])
        self.assertEqual(scene.floors(30.0, 20.0), [(2.0, "art/rock.m3")])

        other = files()
        other["art/door.m3"] = model_file([square(2.0, 1.0), square(2.0, 4.0)], idle=1)
        passable = bytearray(other["map/test/test.4040.area"])
        # The rock's row is the second: the file's 16 bytes, the count and one row before it, its flags at byte 68.
        struct.pack_into("<I", passable, 16 + 4 + 104 + 68, 0x40)
        other["map/test/test.4040.area"] = bytes(passable)
        scene = dungeon_scan.Scene(client_of(other), "Map\\Test")
        self.assertEqual(scene.floors(10.0, 20.0), [(4.0, "art/door.m3")], "the shape the model names for idle")
        self.assertEqual(scene.floors(30.0, 20.0), [], "a passable prop is no floor")

    def test_the_scan_lists_the_worlds_it_is_given_and_refuses_an_unknown_one(self):
        assets = {9: "Map\\Test", 12: "Map\\Test"}
        text = dungeon_scan.listed_worlds(client_of(files()), assets, ["12"])
        self.assertEqual(
            [line.split("\t")[0] for line in text.splitlines()], ["world", "12", "12"], "the world given, and no other"
        )
        with self.assertRaisesRegex(extract_tables.Corrupt, "World 4"):
            dungeon_scan.listed_worlds(client_of(files()), assets, ["9", "4"])

    def test_only_full_squares_of_the_world_are_read(self):
        # A world's folder holds '<name>.<row><column>.area' squares and '_low' files, which are no squares.
        held = files()
        held["map/test/test_low.4040.area"] = b"not a square"
        self.assertEqual(
            [prop.id for prop in dungeon_scan.world_props(client_of(held), "Map\\Test")],
            [500, 501, 502, (7 << 32) | 502],
        )

    def test_a_prop_whose_model_the_client_lacks_has_no_floor(self):
        held = files()
        held["map/test/test.4040.area"] = area_file(
            [(1, "art\\gone.m3", 500, 1.0, (10.0, 0.0, 20.0)), (2, "art\\rock.m3", 501, 1.0, (30.0, 0.0, 20.0))]
        )
        said = io.StringIO()
        with contextlib.redirect_stderr(said):
            scene = dungeon_scan.Scene(client_of(held), "Map\\Test", name_absent=True)
        self.assertEqual(scene.floors(10.0, 20.0), [])
        self.assertEqual(scene.floors(30.0, 20.0), [(2.0, "art/rock.m3")])
        self.assertIn("art/gone.m3", said.getvalue(), "the model the client lacks is named")

    def test_the_placeholder_door_the_client_lacks_is_no_prop_of_the_list(self):
        held = files()
        door = dungeon_scan.ABSENT[0].replace("/", "\\")
        held["map/test/test.4040.area"] = area_file([(1, door, 500, 1.0, (10.0, 0.0, 20.0))])
        self.assertEqual(dungeon_scan.listed(client_of(held), {9: "Map\\Test"}), dungeon_scan.HEADER)

    def test_a_floor_inside_a_solid_body_or_on_an_underside_is_no_floor(self):
        def surface(height, up, model="slab"):
            return dungeon_scan.Surface(height, up, True, model)

        ground = surface(10.0, True, "ground")
        slab = [surface(4.0, False), surface(6.0, True)]
        leaf = [surface(30.0, True, "leaf"), surface(30.0, False, "leaf")]
        for name, surfaces, floors in [
            ("a slab sunk in the ground", slab + [ground], [(10.0, "ground")]),
            ("the ground inside a stair", [surface(8.0, False), ground, surface(12.0, True)], [(12.0, "slab")]),
            ("a bridge over the ground", [ground, surface(14.0, False), surface(15.0, True)], [(10.0, "ground"), (15.0, "slab")]),
            ("a leaf over the ground", [ground] + leaf, [(10.0, "ground")]),
        ]:
            with self.subTest(name):
                self.assertEqual(dungeon_scan.standable(surfaces), floors)

    def test_a_structure_triangle_is_solid_only_with_flags_bit_2(self):
        # The flags of one triangle each; the player's own movement meets bit 0x2 alone
        # (`structure_file.collision_flags`).
        flags = [0x1F, 0x200, 0x208, 0x10, 0x02, 0x08, 0x11F, 0x04]
        vertices = [(float(n), 0.0, float(n % 3)) for n in range(3 * len(flags))]
        data = structure_file((vertices, list(range(len(vertices)))), flags=flags)
        _, indices = dungeon_scan.structure_mesh("art/cave.sector.i3", data)
        self.assertEqual([indices[at] // 3 for at in range(0, len(indices), 3)], [0, 4, 6])

    def test_a_floor_under_a_ceiling_that_faces_up_is_found(self):
        def surface(height, up, model="room"):
            return dungeon_scan.Surface(height, up, True, model)

        floor = surface(0.0, True, "floor")
        above = surface(12.0, True, "above")
        for name, surfaces, floors in [
            ("a ceiling seen from one side", [floor, above, surface(24.0, False)], [(0.0, "floor"), (12.0, "above")]),
            ("the top of a body whose underside is below", [surface(-1.0, False), floor, above], [(12.0, "above")]),
            ("no room for a body under it", [floor, surface(1.5, True, "bed")], [(1.5, "bed")]),
        ]:
            with self.subTest(name):
                self.assertEqual(dungeon_scan.standable(surfaces), floors)


if __name__ == "__main__":
    unittest.main()
