"""Tests of scripts/data/terrain_extract.py: the circles of the quest tables, the area squares a circle's disc
reaches, the files wanted for spawn squares and circles, the refusal of a table it cannot read, and that a
second run finds the folder current only while the wanted files are the ones written.

The planted tests build small game tables in the client's layout (game_table.file) and a small index and
archive (Planted, of scripts/setup/test_extract_tables.py). One test reads the client's real tables and index
and is skipped where they are not installed. The names end in _test, as the step's test list gives them, so
load_tests below collects them (unittest collects only names that start with test)."""

import os
import struct
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "setup"))

import extract_tables  # noqa: E402
import terrain_extract as te  # noqa: E402
from decompiled import Refused  # noqa: E402
from test_extract_tables import Planted  # noqa: E402

BUILD = 16042
EMPTY_AREA = struct.pack("<II", te.AREA_MAGIC, 0)


def plant_table(columns: list[tuple[str, int]], rows: list[tuple]) -> bytes:
    """A game table file holding the columns (name, type) and rows, in the layout game_table.file gives: the
    0x60 header (magic, then at 0x18 the record size, column count, column table, record count, text block
    size and its place), the column entries of 24 bytes, the names padded to 16, then the records and the
    texts of a type 130 column (an offset into the block, from the block's start)."""
    places = []
    place = 0
    for _, type_number in columns:
        size = 8 if type_number in (20, 130) else 4
        place = (place + size - 1) // size * size
        places.append(place)
        place += size
    record_size = (place + 7) // 8 * 8
    entries = b""
    names = b""
    for (name, type_number) in columns:
        encoded = name.encode("utf-16-le") + b"\0\0"
        entries += struct.pack("<IIQH", len(encoded) // 2, 0, len(names), type_number) + bytes(6)
        names += encoded
    column_bytes = entries.ljust((len(entries) + 15) // 16 * 16, b"\0")
    names_end = len(column_bytes) + len(names)
    block_at = (names_end + 15) // 16 * 16
    texts = b""
    records = b""
    for row in rows:
        record = bytearray(record_size)
        for (name, type_number), at, value in zip(columns, places, row):
            if type_number == 4:
                struct.pack_into("<f", record, at, value)
            elif type_number == 130:
                struct.pack_into("<Q", record, at, len(rows) * record_size + len(texts))
                texts += value.encode("utf-16-le") + b"\0\0"
            else:
                struct.pack_into("<I", record, at, value)
        records += bytes(record)
    block = records + texts
    header = bytearray(te.client_files.HEADER_END)
    header[:4] = te.client_files.TABLE_MAGIC
    struct.pack_into("<QQQQQQ", header, 0x18, record_size, len(columns), 0, len(rows), len(block), block_at)
    body = (column_bytes + names).ljust(block_at, b"\0") + block
    return bytes(header) + body


OBJECTIVE_COLUMNS = [("ID", 3), ("type", 3)] + [(column, 3) for column in te.INDICATORS]
QUEST_COLUMNS = [("ID", 3), ("WorldLocation2IdReceiver", 3), ("worldLocation2IdAltReceiver00", 3)]
LOCATION_COLUMNS = [("ID", 3), ("radius", 4), ("worldId", 3), ("position0", 4), ("position2", 4)]


def location_rows(ids: list[int]) -> list[tuple]:
    """One WorldLocation2 row per id: world 7, the centre (id * 2.5, id * 4.5), radius id / 2."""
    return [(id, id / 2, 7, id * 2.5, id * 4.5) for id in ids]


def listed_index(world_names: dict[str, list[tuple[int, int]]]) -> dict[str, extract_tables.IndexedFile]:
    """An index listing, by path, of the area files `Map/<name>/<name>.<rr><cc>.area` of each name's squares."""
    return {
        "Map/%s/%s.%02x%02x.area" % (name, name, row, column): extract_tables.IndexedFile(
            "Map/%s/%s.%02x%02x.area" % (name, name, row, column), 1, 8, 8, bytes(20)
        )
        for name, squares in world_names.items()
        for row, column in squares
    }


def around(row: int, column: int) -> list[tuple[int, int]]:
    return [(near_row, near_column) for near_row in range(row - 2, row + 3) for near_column in range(column - 2, column + 3)]


class CircleTest(unittest.TestCase):
    def a_circle_id_list_holds_the_markers_of_type_3_12_and_23_objectives_and_every_quests_receiver_only_test(self):
        # Objective 1 (type 3) marks 101 and 102, with an indicator of 0 between; 2 (type 12) marks 103; 3 (type 23)
        # marks 104; type 5 and type 22 mark 105 and 106, which no step stands a creature at, and so do types 1, 2,
        # 4, 11, 13 and 24 (110 to 115), the types next to the three; 6 (type 3) marks 999, which has no
        # WorldLocation2 row. Quest 1 receives at 107 and has the alternate receiver 108, which is not
        # read; quest 2 names no receiver (0) and an alternate 109.
        objectives = plant_table(
            OBJECTIVE_COLUMNS,
            [
                (1, 3, 101, 0, 102, 0),
                (2, 12, 0, 103, 0, 0),
                (3, 23, 0, 0, 0, 104),
                (4, 5, 105, 0, 0, 0),
                (5, 22, 106, 0, 0, 0),
                (6, 3, 999, 0, 0, 0),
                (7, 1, 110, 0, 0, 0),
                (8, 2, 111, 0, 0, 0),
                (9, 4, 112, 0, 0, 0),
                (10, 11, 113, 0, 0, 0),
                (11, 13, 114, 0, 0, 0),
                (12, 24, 115, 0, 0, 0),
            ],
        )
        quests = plant_table(QUEST_COLUMNS, [(1, 107, 108), (2, 0, 109)])
        locations = plant_table(LOCATION_COLUMNS, location_rows([101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115]))
        circles, missing = te.quest_circles(objectives, quests, locations)
        self.assertEqual([circle.id for circle in circles], [101, 102, 103, 104, 107])
        self.assertEqual(missing, [999])
        self.assertEqual(circles[0], te.Circle(101, 7, 252.5, 454.5, 50.5))

    def a_circle_id_list_also_holds_the_markers_of_checklist_objectives_test(self):
        # A checklist step (types 14, 18 and 10) stands its units at its circles too (objective_spawn's checklist
        # units); types 13, 27 and 28 stand none.
        objectives = plant_table(
            OBJECTIVE_COLUMNS,
            [(1, 14, 101, 0, 0, 0), (2, 18, 102, 0, 0, 0), (3, 10, 103, 0, 0, 0), (4, 27, 104, 0, 0, 0), (5, 28, 105, 0, 0, 0)],
        )
        quests = plant_table(QUEST_COLUMNS, [(1, 0, 0)])
        locations = plant_table(LOCATION_COLUMNS, location_rows([101, 102, 103, 104, 105]))
        circles, _ = te.quest_circles(objectives, quests, locations)
        self.assertEqual([circle.id for circle in circles], [101, 102, 103])

    def a_circle_wants_its_centre_square_and_the_neighbours_its_disc_reaches_test(self):
        def reach(x: float, z: float, radius: float) -> set[tuple[int, int]]:
            squares = te.reach_squares(te.Circle(1, 5, x, z, radius))
            self.assertEqual({world for world, _, _ in squares}, {5} if squares else set())
            return {(row, column) for _, row, column in squares}

        middle = 256.0  # the middle of square (64, 64): the squares are 512 units wide from the origin
        self.assertEqual(reach(middle, middle, 1.0), {(64, 64)})
        self.assertEqual(reach(512 - 10.0, middle, 1.0), {(64, 64), (64, 65)}, "10 units from the east edge")
        self.assertEqual(reach(middle, 512 - 10.0, 1.0), {(64, 64), (65, 64)}, "10 units from the north edge")
        self.assertEqual(
            reach(512.0, 512.0, 1.0), {(64, 64), (64, 65), (65, 64), (65, 65)}, "at a corner: the four squares"
        )
        span = reach(middle, middle, 1096.0)  # 1,096 + 32 reaches 872 below 0 and 1,384 above: squares -2 to 2
        self.assertEqual(span, {(row, column) for row in range(62, 67) for column in range(62, 67)})
        # The row is from z and the column from x: x is 5 squares east of the origin's, z one south of it.
        self.assertEqual(reach(5 * 512 + middle, -middle, 1.0), {(63, 69)})
        # Outside rows and columns 0 to 0x7f a square is left out: wholly outside gives none, an edge circle its
        # inside. The client's name parser accepts 0x80 too (0x1402dcb7a, `< 0x81`), but the server's ground holds
        # 128 rows and columns (data/world/terrain: key row * 128 + column) and reads no 0x80 file, and the
        # client's index lists none (15,051 Map area files, none past 0x7f), so the one bound is 0x7f.
        self.assertEqual(reach(70_000.0, middle, 1.0), set())
        self.assertEqual(reach(middle, -40_000.0, 1.0), set())
        self.assertEqual(reach(-64 * 512 + 10.0, middle, 1.0), {(64, 0)})
        self.assertEqual(reach(64 * 512 + 256.0, middle, 1.0), set(), "column 0x80 is past the ground's 0x7f")
        self.assertEqual(reach(63 * 512 + 256.0, middle, 1.0), {(64, 0x7f)})

    def a_circle_square_gets_no_eight_neighbours_but_a_spawn_square_still_does_test(self):
        # Alpha's index holds a block of squares around the spawn square (64, 64) and around the circle's centre
        # square (100, 100), the square (110, 110) alone and not (111, 111); it holds no (20, 20) either.
        listed = listed_index({"Alpha": around(64, 64) + around(100, 100) + [(110, 110)]})
        assets = {5: "Map\\Alpha"}
        middle = 256.0  # the middle of a square, whose first is 64 squares west and south of the origin
        listed_centre = te.Circle(1, 5, 36 * 512 + middle, 36 * 512 + middle, 1.0)  # square (100, 100)
        alone = te.Circle(2, 5, 46 * 512 + middle, 46 * 512 + middle, 1.0)  # square (110, 110)
        gone = te.Circle(3, 5, 47 * 512 + middle, 47 * 512 + middle, 1.0)  # square (111, 111): no area file
        wanted, counts, no_file = te.wanted_files(
            {(5, 64, 64), (5, 20, 20)}, [listed_centre, alone, gone], assets, listed
        )
        spawn_files = {"Alpha/%02x%02x.heights" % (row, column) for row in range(63, 66) for column in range(63, 66)}
        self.assertEqual(set(wanted), spawn_files | {"Alpha/6464.heights", "Alpha/6e6e.heights"})
        self.assertEqual(
            counts,
            {
                "spawn squares with no area file": 1,
                "circle squares with no area file": 1,
                "worlds with no area file": 0,
            },
        )
        self.assertEqual(no_file, [(5, 111, 111)], "the circle squares with no area file, by world, row and column")

    def a_table_without_a_needed_column_or_of_an_unknown_column_type_is_refused_naming_it_test(self):
        objectives = plant_table(OBJECTIVE_COLUMNS, [(1, 3, 101, 0, 0, 0)])
        quests = plant_table(QUEST_COLUMNS, [(1, 107, 108)])
        without_radius = plant_table(
            [("ID", 3), ("worldId", 3), ("position0", 4), ("position2", 4)], [(101, 7, 1.0, 2.0)]
        )
        with self.assertRaisesRegex(Refused, r"WorldLocation2\.tbl lacks a radius \(type 4\) column"):
            te.quest_circles(objectives, quests, without_radius)
        unknown_type = plant_table(LOCATION_COLUMNS + [("mystery", 9)], [(101, 1.0, 7, 1.0, 2.0, 0)])
        with self.assertRaisesRegex(Refused, r"WorldLocation2\.tbl column 5 \(mystery\) has type 9"):
            te.quest_circles(objectives, quests, unknown_type)
        # The same table without the unknown column is read, and so is a text column (World.tbl's assetPath).
        circles, _ = te.quest_circles(objectives, quests, plant_table(LOCATION_COLUMNS, [(101, 1.0, 7, 1.0, 2.0)]))
        self.assertEqual(circles, [te.Circle(101, 7, 1.0, 2.0, 1.0)])
        world = plant_table([("ID", 3), ("assetPath", 130)], [(3, "Map\\Alpha"), (4, "Map\\Beta")])
        self.assertEqual(te.world_assets(world), {3: "Map\\Alpha", 4: "Map\\Beta"})

    def a_second_run_with_nothing_changed_is_current_and_a_new_circle_makes_it_extract_again_test(self):
        listed_files = [("Map/Alpha/Alpha.4040.area", EMPTY_AREA, 1), ("Map/Alpha/Alpha.4646.area", EMPTY_AREA, 1)]
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            planted = Planted(root, listed_files, build=BUILD)
            listed = {
                file.path: file
                for file in extract_tables.read_index((planted.patch / "ClientData.index").read_bytes())
                if file.path.endswith(".area")
            }
            assets = {5: "Map\\Alpha"}
            folder = root / "terrain"
            before, _, none = te.wanted_files({(5, 64, 64)}, [], assets, listed)
            self.assertEqual(none, [])
            self.assertEqual(set(before), {"Alpha/4040.heights"}, "the 8 neighbours with no file are left out")
            self.assertFalse(te.is_current(folder, BUILD, before, none), "no folder yet")
            te.extract(planted.patch, folder, before, none, BUILD)
            self.assertTrue(te.is_current(folder, BUILD, before, none), "a second run with nothing changed")
            # A circle in the square (70, 70) wants a file the state.json written from the spawn squares lacks.
            circle = te.Circle(1, 5, 6 * 512 + 256.0, 6 * 512 + 256.0, 1.0)
            after, _, none = te.wanted_files({(5, 64, 64)}, [circle], assets, listed)
            self.assertEqual(set(after), {"Alpha/4040.heights", "Alpha/4646.heights"})
            self.assertFalse(te.is_current(folder, BUILD, after, none), "a new circle wants another file")
            te.extract(planted.patch, folder, after, none, BUILD)
            self.assertTrue(te.is_current(folder, BUILD, after, none))
            self.assertTrue((folder / "Alpha" / "4646.heights").is_file())
            # A circle centred in a square with no area file adds no file, but state.json names the square, so
            # a folder written before the circle is not current.
            gone = te.Circle(2, 5, 9 * 512 + 256.0, 9 * 512 + 256.0, 1.0)  # square (73, 73): no area file
            both, _, none = te.wanted_files({(5, 64, 64)}, [circle, gone], assets, listed)
            self.assertEqual(set(both), set(after))
            self.assertEqual(none, [(5, 73, 73)])
            self.assertFalse(te.is_current(folder, BUILD, both, none), "a new square with no area file is not in state.json")
            te.extract(planted.patch, folder, both, none, BUILD)
            self.assertTrue(te.is_current(folder, BUILD, both, none))
            self.assertEqual(te.load_state(folder)["circle_squares_with_no_area_file"], [[5, 73, 73]])


def real_data_present() -> bool:
    if "WILDSTAR_CLIENT_EXE" not in os.environ:
        return False
    tables = extract_tables.table_folder(os.environ)
    patch = extract_tables.patch_folder(os.environ)
    names = [tables / (name + ".tbl") for name in ("World", "WorldLocation2", "QuestObjective", "Quest2")]
    return all(path.is_file() for path in names) and (patch / extract_tables.INDEX_NAME).is_file()


# The circle ids the real tables name that WorldLocation2.tbl has no row for, with the quest that names each:
# the markers of QuestObjective 3243 to 3246 (type 12, Quest2 2677), 3738 (Quest2 2937) and 21331 (Quest2 6352),
# and the receivers of Quest2 3130, 3136, 3131 and 3647.
IDS_WITH_NO_ROW = [5399, 5400, 5401, 5402, 6380, 6770, 6771, 6772, 8579, 32538]


@unittest.skipUnless(real_data_present(), "the client's tables and index are not installed")
class RealTablesTest(unittest.TestCase):
    def the_real_tables_name_circles_whose_centre_squares_are_all_wanted_test(self):
        tables = extract_tables.table_folder(os.environ)
        patch = extract_tables.patch_folder(os.environ)
        read = {name: (tables / (name + ".tbl")).read_bytes() for name in ("World", "WorldLocation2", "QuestObjective", "Quest2")}
        circles, missing = te.quest_circles(read["QuestObjective"], read["Quest2"], read["WorldLocation2"])
        self.assertEqual(missing, IDS_WITH_NO_ROW)
        self.assertNotEqual(circles, [])
        index = (patch / extract_tables.INDEX_NAME).read_bytes()
        listed = {f.path: f for f in extract_tables.read_index(index) if f.path.startswith("Map/") and f.path.endswith(".area")}
        assets = te.world_assets(read["World"])
        wanted, counts, no_file = te.wanted_files(set(), circles, assets, listed)
        by_lower = {path.lower() for path in listed}
        without_file = set()
        for circle in circles:
            row, column = te.cell(circle.x, circle.z)
            self.assertTrue(0 <= row <= te.AREA_LIMIT and 0 <= column <= te.AREA_LIMIT, "circle %d's centre square" % circle.id)
            folder = assets[circle.world_id].replace("\\", "/")
            name = folder.rsplit("/", 1)[-1]
            if "%s/%s.%02x%02x.area" % (folder.lower(), name.lower(), row, column) in by_lower:
                self.assertIn("%s/%02x%02x.heights" % (name, row, column), wanted, "circle %d's centre square" % circle.id)
            else:
                without_file.add((circle.world_id, row, column))
        self.assertEqual(len(without_file), counts["circle squares with no area file"])
        self.assertEqual(sorted(without_file), no_file, "the squares the extractor names, one by one")


def load_tests(loader, tests, pattern):
    """Adds the tests whose names end in _test (unittest collects only the names that start with test)."""
    for case in (CircleTest, RealTablesTest):
        for name in dir(case):
            if name.endswith("_test"):
                tests.addTest(case(name))
    return tests


if __name__ == "__main__":
    unittest.main()
