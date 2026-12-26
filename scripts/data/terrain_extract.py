"""The server's ground files: the height layer of every area file the server's units stand in (and its
8 neighbours) and of every area file a quest step's circle reaches, read from the client's archive into a
folder outside every git tree.

    python3.13 -I scripts/data/terrain_extract.py [--also FILE]

Run with ~/.genesis-prime/env.sh read (WILDSTAR_CLIENT_EXE names the client, whose Patch folder holds
ClientData.index and ClientData.archive; PGHOST, PGPORT and PGUSER name the Postgres that holds the spawn
table) and with the client's game tables extracted (scripts/setup/extract_tables.py), for World.tbl,
WorldLocation2.tbl, QuestObjective.tbl and Quest2.tbl.
Reads: Patch/ClientData.index and .archive (a ClientData.index of any build but 16042 is refused), those four
tables in $GENESIS_TABLE_DIR, and the `spawn` table of the database named by $GENESIS_TERRAIN_DATABASE (no
default: a database with an older seed would leave out the squares of every row stored since, so it is refused
unset), and with --also the places of FILE, one `world,x,z` line each (`tools/import_retail_giver
--missing-ground` writes it for the stands that wait for ground).
Writes: the terrain folder, $GENESIS_TERRAIN_DIR, else $GENESIS_HOME/terrain, else
~/.genesis-prime/terrain; one folder inside this repository or any git working tree is refused, as the
client's data never goes into one. The folder is replaced as a whole, so one that holds files and no
state.json was not made by this tool and is refused. Two runs at once are not guarded.

Which files: for each distinct (world, area square) a spawn row stands in (area_file.cell: row 64 + floor(z / 512),
column 64 + floor(x / 512)), and of each place of --also, and each of its 8 neighbouring squares, the world's area file
`Map/<asset>/<last part of asset>.<rr><cc>.area` when the index lists it (asset is World.tbl's assetPath).
A square with no file in the index is left out and counted in the report; so is a world whose asset holds no
area file.
Each circle a quest step puts a unit at (quest_circles: the markers of talk, use and choice objectives, types 3,
12 and 23, of checklist objectives, types 10, 14 and 18, and each quest's receiver circle) adds the files of the
squares its disc reaches (reach_squares: the box of its radius plus 32 around the centre, not the 8 neighbours),
so that a creature standing there in a world with no spawn row reads the client's ground. A circle's centre
square the index lists no area file for is counted in the report, and the client has no ground there either (a
World row whose folder lacks the files loads with no terrain).

Each file is checked against the SHA-1 its index holds before it is read (extract_tables.archive_contents).
One `<asset's last part>/<rrcc>.heights` is written per area file (rr and cc in lower-case hex, as the client's
file names), 184,864 bytes each, the client's own bytes of layer 0 of each chunk, unchanged:
  - bytes 0 to 31: a presence mask over the area file's 256 chunk slots (area_file.ground_height: slot =
    z row * 16 + x column); bit (slot % 8) of byte (slot / 8) is set when the slot holds a chunk;
  - then 256 slots of 722 bytes (19 by 19 little-endian u16 values, the rows along z, vertices -1 to 17 on
    each axis; 0x14037d790 builds the height from them), slot s at byte 32 + 722 * s. A slot with no chunk is
    zero-filled. A chunk whose layer flags lack layer 0 holds the client's shared default, every value 0x1fff
    (0x140c41340), and its bit is set.
The area file is read as 0x1402df540 (magic 'aera', version 0, tagged records), its 'CHNK' record as
0x1402df8a0 (a word of size and slots to skip, then the chunk) and each chunk as 0x1402e4ec0 (a word of layer
flags, the bytes of each flagged layer in bit order with layer 0 first, then tagged records to the end: one
'PROP' at most, and at most one each of 'WAtG', 'wbsP' and 'curD', whose counted entries must fill the record
exactly). A file holding a chunk the client's reader would refuse, at any layer or record, is refused here,
naming it; the run fails and the folder is as it was.

The report gives the file count, the bytes written and the time. state.json (build, and per file the area file's
path and index SHA-1 and the SHA-1 of the file written, and the circle squares with no area file) lets a second
run with nothing changed print "current" and write nothing: it compares the wanted files with state.json and
hashes each file in the folder.
"""

import hashlib
import itertools
import json
import math
import os
import shutil
import struct
import subprocess
import sys
import time
from collections.abc import Sequence
from pathlib import Path
from typing import NamedTuple

REPOSITORY = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(REPOSITORY / ".claude" / "skills" / "decoding-the-client" / "scripts"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "setup"))

import client_files  # noqa: E402
import decompiled  # noqa: E402
import extract_tables  # noqa: E402
from decompiled import Refused  # noqa: E402

STATE_FILE = "state.json"
FORMAT_VERSION = 1
AREA_MAGIC = 0x61726561  # 'aera' on disk, 0x1402df540
CHUNK_TAG = 0x43484E4B  # 'KNHC' on disk, the client's 'CHNK'
SLOTS = 256
LAYER_SIZE = 722  # 19 * 19 * 2, 0x140c41340
# Byte size of each of a chunk's 32 layers, in flag-bit order: the layer table's (max z - min z) * row bytes,
# row by row (0x140c41340, 56-byte rows; 0x1402e4ec0 steps through them).
LAYER_SIZES = (
    722, 16, 8450, 8450, 8450, 4, 64, 16, 4225, 2178, 4, 578, 1, 4624, 2312, 8450,
    4096, 2312, 2312, 2312, 2312, 1, 16, 16900, 8, 8450, 21316, 4096, 16, 8450, 8450, 2312,
)  # fmt: skip
# The chunk's trailing tagged records, as the words the client compares (0x1402e4ec0); other tags are skipped.
WATER_TAG, WATER_SKY_TAG, CURVE_TAG, PROP_TAG = 0x57417447, 0x77627350, 0x63757244, 0x50524F50
MASK_SIZE = SLOTS // 8
FILE_SIZE = MASK_SIZE + SLOTS * LAYER_SIZE
DEFAULT_LAYER = struct.pack("<H", 0x1FFF) * (19 * 19)
AREA_SIZE = 512
AREA_ORIGIN = 64  # area_file.cell
# ParseAreaFileName 0x1402dca80 takes each digit pair up to 0x80 (0x1402dcb7a `< 0x81`), but the server's ground
# holds rows and columns 0 to 0x7f (data/world/terrain: key row * 128 + column) and its folder reader refuses
# a name past it, and the client's index lists no area file past 0x7f (15,051 under Map/), so the one bound is 0x7f.
AREA_LIMIT = 0x7F
CIRCLE_PAD = 32.0  # a marked guess, reach_squares
CIRCLE_OBJECTIVE_TYPES = (3, 10, 12, 14, 18, 23)  # QuestObjective types whose markers a creature stands at, quest_circles
INDICATORS = ["worldLocationsIdIndicator0%d" % number for number in range(4)]
TABLES = ("World", "WorldLocation2", "QuestObjective", "Quest2")  # the client tables the extractor reads


def terrain_folder(env) -> Path:
    """The folder named in the module's description; raises Refused for one inside a git tree."""
    return decompiled.outside_work_tree_folder(env, "GENESIS_TERRAIN_DIR", "terrain", "the client's ground heights")


def area_records(name: str, data: bytes):
    """Each record of one area file's bytes as its tag and body; raises Corrupt (naming the area file) for one
    the client's reader refuses."""

    def refuse(reason: str):
        raise extract_tables.Corrupt(name, reason)

    if len(data) < 8:
        refuse("shorter than the magic and version words")
    magic, version = struct.unpack_from("<II", data, 0)
    if magic != AREA_MAGIC or version != 0:
        refuse("does not start with the magic 'aera' and version 0")
    at = 8
    while at < len(data):
        if len(data) - at < 8:
            refuse("a record's tag and size run past the end")
        tag, size = struct.unpack_from("<II", data, at)
        at += 8
        if size > len(data) - at:
            refuse("a record of %d bytes runs past the end" % size)
        yield tag, data[at : at + size]
        at += size


def heights_of_area(name: str, data: bytes) -> bytes:
    """The .heights file's bytes for one area file's bytes; raises Corrupt as area_records does, and for a
    chunk the client's reader refuses."""

    def refuse(reason: str):
        raise extract_tables.Corrupt(name, reason)

    mask = bytearray(MASK_SIZE)
    layers = [bytes(LAYER_SIZE)] * SLOTS
    for tag, body in area_records(name, data):
        if tag == CHUNK_TAG:
            _read_chunks(body, mask, layers, refuse)
    return bytes(mask) + b"".join(layers)


def _read_chunks(payload: bytes, mask: bytearray, layers: list[bytes], refuse) -> None:
    """Fills mask and layers from one CHNK record's payload (0x1402df8a0)."""
    at = 0
    slot = 0
    while at < len(payload):
        if len(payload) - at < 4:
            refuse("a chunk's size word runs past the end")
        (word,) = struct.unpack_from("<I", payload, at)
        at += 4
        slot += word >> 24
        size = word & 0xFFFFFF
        if slot >= SLOTS:
            refuse("a chunk is in slot %d, past 255" % slot)
        if size > len(payload) - at:
            refuse("the chunk of slot %d runs past the end" % slot)
        chunk = payload[at : at + size]
        at += size
        layers[slot] = _chunk_height_layer(chunk, slot, refuse)
        mask[slot // 8] |= 1 << (slot % 8)
        slot += 1


def _chunk_height_layer(chunk: bytes, slot: int, refuse) -> bytes:
    """Layer 0 of one chunk's bytes (the shared default when its flags lack layer 0), after walking the whole
    chunk as LoadTerrainChunk 0x1402e4ec0 does: every flagged layer's bytes, then the tagged records to the end."""
    if len(chunk) < 4:
        refuse("the chunk of slot %d is shorter than its layer flags word" % slot)
    (flags,) = struct.unpack_from("<I", chunk, 0)
    at = 4
    for bit in range(32):
        if flags >> bit & 1:
            if len(chunk) - at < LAYER_SIZES[bit]:
                refuse("the chunk of slot %d is shorter than its layer %d" % (slot, bit))
            at += LAYER_SIZES[bit]
    height = chunk[4 : 4 + LAYER_SIZE] if flags & 1 else DEFAULT_LAYER
    seen: set[int] = set()
    while at < len(chunk):
        if len(chunk) - at < 8:
            refuse("a record's tag and size in the chunk of slot %d run past the end" % slot)
        tag, size = struct.unpack_from("<II", chunk, at)
        at += 8
        if size > len(chunk) - at:
            refuse("a record of %d bytes in the chunk of slot %d runs past the end" % (size, slot))
        body = chunk[at : at + size]
        at += size
        if tag in (PROP_TAG, WATER_TAG, WATER_SKY_TAG, CURVE_TAG):
            if tag in seen:
                refuse("the chunk of slot %d holds a second record of tag 0x%08X" % (slot, tag))
            seen.add(tag)
            if tag != PROP_TAG:
                _walk_counted_entries(tag, body, slot, refuse)
    return height


def _walk_counted_entries(tag: int, body: bytes, slot: int, refuse) -> None:
    """Checks a 'WAtG', 'wbsP' or 'curD' record body as the client's reader does: a count word, then that many
    entries, the bytes ending exactly at the body's end. A 'WAtG' entry is 0x50 fixed bytes, a run of the word
    at 0x40 times 4 bytes, and a run of the word at 0x44 times 0x48 bytes (0x1402e5720); a 'wbsP' entry the
    same with 0x18 bytes in the first run (0x1402e5860); a 'curD' entry a count word and that many 12-byte
    items (0x1402e59b0)."""
    if len(body) < 4:
        refuse("the chunk of slot %d holds a record of tag 0x%08X shorter than its count word" % (slot, tag))
    (count,) = struct.unpack_from("<I", body, 0)
    at = 4
    for _ in range(count):
        left = len(body) - at
        if tag == CURVE_TAG:
            if left < 4:
                refuse("an entry of the chunk of slot %d's curve record runs past the end" % slot)
            (items,) = struct.unpack_from("<I", body, at)
            if left - 4 < items * 12:
                refuse("an entry of the chunk of slot %d's curve record runs past the end" % slot)
            at += 4 + items * 12
            continue
        if left < 0x50:
            refuse("an entry of the chunk of slot %d's record of tag 0x%08X runs past the end" % (slot, tag))
        first, second = struct.unpack_from("<II", body, at + 0x40)
        first_bytes = first * (4 if tag == WATER_TAG else 0x18)
        if left - 0x50 < first_bytes or left - 0x50 - first_bytes < second * 0x48:
            refuse("an entry of the chunk of slot %d's record of tag 0x%08X runs past the end" % (slot, tag))
        at += 0x50 + first_bytes + second * 0x48
    if at != len(body):
        refuse("the chunk of slot %d's record of tag 0x%08X holds bytes after its last entry" % (slot, tag))


def table_rows(table: bytes, name: str, columns: dict[str, int]) -> list[dict[str, int | float | str]]:
    """The rows of a game table (game_table.file layout: the header, the column table, the records and the
    text block), each as the values of the named columns: `columns` maps a column's name to its type, 3 an
    unsigned integer, 4 a float, 130 a text (the offset in the record is into the text block, the text UTF-16
    to its ending zero). Raises Refused, naming the table and the column, for a file that is not a game
    table, a column of a type this reader does not know (a type of 3, 4, 11, 20 or 130 is known), or a named
    column the table lacks or holds as another type. Own reader: client_files' spell4_text_ids reads Spell4's
    integer columns only, and no shared reader of a string column exists."""
    if len(table) < client_files.HEADER_END or table[:4] != client_files.TABLE_MAGIC:
        raise Refused("%s does not start %r" % (name, client_files.TABLE_MAGIC))
    record_size, column_count, column_table, record_count, block_size, block_at = struct.unpack_from("<QQQQQQ", table, 0x18)
    body = table[client_files.HEADER_END :]
    names_at = column_table + (24 * column_count + 15) // 16 * 16
    if names_at > len(body) or block_at + block_size > len(body) or record_count * record_size > block_size:
        raise Refused("%s's columns or records run past the end of the file" % name)
    where: dict[str, tuple[int, int]] = {}
    place = 0
    for number in range(column_count):
        name_length, _, name_at, type_number = struct.unpack_from("<IIQH", body, column_table + 24 * number)
        size = 8 if type_number in (20, 130) else 4
        start = names_at + name_at
        column = body[start : start + 2 * name_length - 2].decode("utf-16-le", errors="replace")
        if type_number not in (3, 4, 11, 20, 130):
            raise Refused("%s column %d (%s) has type %d, which this reader does not know" % (name, number, column, type_number))
        place = (place + size - 1) // size * size
        where[column] = (place, type_number)
        place += size
    for column, type_number in columns.items():
        if where.get(column, (None, None))[1] != type_number:
            raise Refused("%s lacks a %s (type %d) column" % (name, column, type_number))
    rows = []
    for record in range(record_count):
        base = block_at + record * record_size
        row: dict[str, int | float | str] = {}
        for column, type_number in columns.items():
            at = base + where[column][0]
            if type_number == 4:
                (row[column],) = struct.unpack_from("<f", body, at)
            elif type_number == 130:
                (offset,) = struct.unpack_from("<Q", body, at)
                start = end = block_at + offset
                while body[end : end + 2] != b"\0\0" or (end - start) % 2:
                    end += 1
                    if end >= len(body):
                        raise Refused("%s row %d's %s has no ending zero" % (name, record, column))
                row[column] = body[start:end].decode("utf-16-le")
            else:
                (row[column],) = struct.unpack_from("<I", body, at)
        rows.append(row)
    return rows


def world_assets(table: bytes) -> dict[int, str]:
    """World.tbl's assetPath by world id (World.tbl: ID, then assetPath); raises Refused as table_rows does."""
    return {row["ID"]: row["assetPath"] for row in table_rows(table, "World.tbl", {"ID": 3, "assetPath": 130})}  # type: ignore[misc]


class Circle(NamedTuple):
    """A WorldLocation2 row a quest step puts a unit at: its id, world, centre (x is position0, z position2)
    and radius."""

    id: int
    world_id: int
    x: float
    z: float
    radius: float


def quest_circles(objectives: bytes, quests: bytes, locations: bytes) -> tuple[list[Circle], list[int]]:
    """The circles the server stands a quest step's creature at, by id, and the ids with no WorldLocation2 row.
    Each is the marker (worldLocationsIdIndicator00 to 03, an id of 0 naming none) of a QuestObjective of type 3,
    12 or 23 (talk, use, choice: objective_spawn.step_pairs reads the same), or of type 10, 14 or 18 (checklists:
    objective_spawn.checklist_stands), or a Quest2's
    WorldLocation2IdReceiver (objective_spawn.receiver_pairs; its alternate receiver circles are not read).
    Takes the bytes of QuestObjective.tbl, Quest2.tbl and WorldLocation2.tbl; raises Refused as table_rows does."""
    wanted: set[int] = set()
    for row in table_rows(objectives, "QuestObjective.tbl", {"type": 3, **{column: 3 for column in INDICATORS}}):
        if row["type"] in CIRCLE_OBJECTIVE_TYPES:
            wanted.update(row[column] for column in INDICATORS)  # type: ignore[misc]
    wanted.update(row["WorldLocation2IdReceiver"] for row in table_rows(quests, "Quest2.tbl", {"WorldLocation2IdReceiver": 3}))  # type: ignore[misc]
    wanted.discard(0)
    held = {
        row["ID"]: Circle(row["ID"], row["worldId"], row["position0"], row["position2"], row["radius"])  # type: ignore[arg-type]
        for row in table_rows(
            locations, "WorldLocation2.tbl", {"ID": 3, "worldId": 3, "position0": 4, "position2": 4, "radius": 4}
        )
    }
    return [held[id] for id in sorted(wanted) if id in held], [id for id in sorted(wanted) if id not in held]


def cell(x: float, z: float) -> tuple[int, int]:
    """The area row and column of a place (area_file.cell)."""
    return AREA_ORIGIN + math.floor(z / AREA_SIZE), AREA_ORIGIN + math.floor(x / AREA_SIZE)


def area_path(asset: str, row: int, column: int) -> str:
    """The lower-case index path of the area file at this row and column of a world's asset path."""
    folder = asset.replace("\\", "/").lower()
    return "%s/%s.%02x%02x.area" % (folder, folder.rsplit("/", 1)[-1], row, column)


def squares_in(world_id: int, first: tuple[int, int], last: tuple[int, int]) -> set[tuple[int, int, int]]:
    """The (world id, area row, area column) of the squares of the box from `first` to `last` (row, column),
    rows and columns 0 to AREA_LIMIT only."""
    return {
        (world_id, row, column)
        for row in range(max(first[0], 0), min(last[0], AREA_LIMIT) + 1)
        for column in range(max(first[1], 0), min(last[1], AREA_LIMIT) + 1)
    }


def reach_squares(circle: Circle) -> set[tuple[int, int, int]]:
    """The (world id, area row, area column) of every square the circle's disc reaches, rows and columns 0 to
    AREA_LIMIT only: the squares the box of its radius plus CIRCLE_PAD around its
    centre covers. The pad is a marked guess: the creatures of a circle stand up to half its radius from the
    centre (objective_spawn.ring_radius), and one 32-unit chunk covers the ring's widening for many units; a
    stand outside it reads no ground and keeps the circle's own height."""
    reach = circle.radius + CIRCLE_PAD
    return squares_in(circle.world_id, cell(circle.x - reach, circle.z - reach), cell(circle.x + reach, circle.z + reach))


def query_rows(database: str, query: str, what: str) -> list[list[str]]:
    """Each row of the query's answer as its columns' texts, read by psql; raises Refused naming what it could not
    read."""
    done = subprocess.run(["psql", "-X", "-At", "-F", "\t", "-d", database, "-c", query], capture_output=True, text=True)
    if done.returncode != 0:
        raise Refused("psql could not read %s of %s (PGHOST, PGPORT and PGUSER are set by env.sh): %s" % (what, database, done.stderr.strip()))
    return [line.split("\t") for line in done.stdout.splitlines()]


def spawn_squares(database: str) -> set[tuple[int, int, int]]:
    """The distinct (world id, area row, area column) of the spawn table's rows (area_file.cell)."""
    query = "select distinct world_id, 64 + floor(z / 512)::int, 64 + floor(x / 512)::int from spawn"
    return {tuple(int(part) for part in row) for row in query_rows(database, query, "the spawn table")}  # type: ignore[misc]


def listed_places(path: Path) -> list[tuple[int, float, float]]:
    """The (world id, x, z) places of a ground list, one `world,x,z` line each; raises Refused for a file that
    cannot be read or a line that is not one."""
    try:
        lines = path.read_text().splitlines()
    except (OSError, UnicodeError) as bad:
        raise Refused("%s cannot be read (%s)" % (path, bad)) from None
    places = []
    for number, line in enumerate(lines, 1):
        try:
            world, x, z = line.split(",")
            place = (int(world), float(x), float(z))
            if not (math.isfinite(place[1]) and math.isfinite(place[2])):
                raise ValueError("not a finite place")
            places.append(place)
        except ValueError:
            raise Refused("%s line %d is not `world,x,z`: %r" % (path, number, line)) from None
    return places


def spawn_database(env) -> str:
    """The database whose spawn rows say which ground to take; raises Refused when none is named."""
    database = env.get("GENESIS_TERRAIN_DATABASE")
    if not database:
        raise Refused("GENESIS_TERRAIN_DATABASE is not set: it names the database whose spawn rows say which ground to take")
    return database


def wanted_files(
    squares: set[tuple[int, int, int]],
    circles: list[Circle],
    assets: dict[int, str],
    listed: dict[str, extract_tables.IndexedFile],
    places: Sequence[tuple[int, float, float]] = (),
) -> tuple[dict[str, extract_tables.IndexedFile], dict[str, int], list[tuple[int, int, int]]]:
    """The area files to read, keyed by their .heights path (`<name>/<rrcc>.heights`) with the area file's
    index entry: those of each spawn square and its 8 neighbours, and of the squares each circle's disc
    reaches (reach_squares, not the 8 neighbours). The square of each of `places` (world id, x, z) is taken as
    a spawn square's is. Also the report's counts: the spawn squares and the circles' centre squares with no
    area file in the index (each square once, in a world with an asset row), the listed places with none (every
    place counted, those in a world with no asset row among them), and the
    worlds with no asset row or no area file at all. Also the (world id, area row, area column) of each circle
    centre square with no area file in the index that is no spawn square, sorted: the same squares the count
    holds, which state.json keeps so a test can tell a stand with no file from a square the extractor missed."""
    by_lower = {path.lower(): file for path, file in listed.items()}
    listed_squares = [(world_id, *cell(x, z)) for world_id, x, z in places]
    near: set[tuple[int, int, int]] = set()
    for world_id, row, column in squares | set(listed_squares):
        near |= squares_in(world_id, (row - 1, column - 1), (row + 1, column + 1))
    reached = near.union(*(reach_squares(circle) for circle in circles))
    centres = {(circle.world_id, *cell(circle.x, circle.z)) for circle in circles}
    wanted: dict[str, extract_tables.IndexedFile] = {}
    spawn_squares_without_file = 0
    filed: set[tuple[int, int, int]] = set()
    circles_without_file: list[tuple[int, int, int]] = []
    worlds_without_file = 0
    every = reached | squares | centres | set(listed_squares)
    for world_id, in_world in itertools.groupby(sorted(every), key=lambda square: square[0]):
        asset = assets.get(world_id)
        if asset is None:
            worlds_without_file += 1
            continue
        name = asset.replace("\\", "/").rsplit("/", 1)[-1]
        found = False
        for square in in_world:
            _, row, column = square
            area = by_lower.get(area_path(asset, row, column))
            if area is not None:
                filed.add(square)
            if area is not None and square in reached:
                wanted["%s/%02x%02x.heights" % (name, row, column)] = area
                found = True
            elif area is None:
                spawn_squares_without_file += square in squares
                if square in centres and square not in squares:
                    circles_without_file.append(square)
        worlds_without_file += not found
    return wanted, {
        "spawn squares with no area file": spawn_squares_without_file,
        "circle squares with no area file": len(circles_without_file),
        "worlds with no area file": worlds_without_file,
        "listed places with no area file": sum(square not in filed for square in listed_squares),
    }, circles_without_file


def _state(
    build: int, wanted: dict[str, extract_tables.IndexedFile], no_file: list[tuple[int, int, int]], written: dict[str, str]
) -> dict:
    return {
        "format": FORMAT_VERSION,
        "build": build,
        "circle_squares_with_no_area_file": [list(square) for square in no_file],
        "files": {key: {"area": wanted[key].path, "sha1": wanted[key].sha1.hex(), "content_sha1": written[key]} for key in sorted(wanted)},
    }


def load_state(folder: Path) -> dict | None:
    """state.json of the folder, or None when there is none; raises Refused when it is not one this tool wrote."""
    path = folder / STATE_FILE
    if not path.is_file():
        return None
    try:
        saved = json.loads(path.read_text())
        if saved["format"] != FORMAT_VERSION or not isinstance(saved["build"], int):
            raise TypeError("another format or build")
        for key, entry in saved["files"].items():
            for field in ("area", "sha1", "content_sha1"):
                if not isinstance(entry[field], str):
                    raise TypeError("%s: %s is not text" % (key, field))
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as bad:
        raise Refused("%s cannot be read (%s); remove the folder to extract again" % (path, bad)) from None
    return saved


def is_current(
    folder: Path, build: int, wanted: dict[str, extract_tables.IndexedFile], no_file: list[tuple[int, int, int]]
) -> bool:
    """Whether state.json and the folder hold exactly the wanted files, from the index's SHA-1s, as written, and
    state.json names the same circle squares with no area file (one written before it did is not current)."""
    saved = load_state(folder)
    if saved is None or saved["build"] != build or saved["files"].keys() != wanted.keys():
        return False
    if saved.get("circle_squares_with_no_area_file") != [list(square) for square in no_file]:
        return False
    for key, file in wanted.items():
        entry = saved["files"][key]
        on_disk = folder / key
        if entry["sha1"] != file.sha1.hex() or not on_disk.is_file() or on_disk.stat().st_size != FILE_SIZE:
            return False
        with open(on_disk, "rb") as content:
            if hashlib.file_digest(content, "sha1").hexdigest() != entry["content_sha1"]:
                return False
    return True


def extract(
    patch: Path,
    folder: Path,
    wanted: dict[str, extract_tables.IndexedFile],
    no_file: list[tuple[int, int, int]],
    build: int,
) -> int:
    """Writes the wanted files into folder as a whole (extract_tables' staging and swap); returns the bytes
    written. Raises Corrupt naming the area file that fails, or Refused for a folder this tool did not make;
    the folder is as it was after any failure."""
    folder.parent.mkdir(parents=True, exist_ok=True)
    if folder.exists() and any(folder.iterdir()) and not (folder / STATE_FILE).is_file():
        raise Refused("%s holds files and no %s: it is not a folder this tool made, and it is replaced as a whole" % (folder, STATE_FILE))
    extract_tables.recover(folder)
    staging = extract_tables.staging_of(folder)
    staging.mkdir()
    try:
        written: dict[str, str] = {}
        total = 0
        for key, data in extract_tables.archive_contents(patch / "ClientData.archive", wanted):
            heights = heights_of_area(wanted[key].path, data)
            target = staging / key
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(heights)
            written[key] = hashlib.sha1(heights).hexdigest()
            total += len(heights)
        (staging / STATE_FILE).write_text(json.dumps(_state(build, wanted, no_file, written), indent=0) + "\n")
        extract_tables.swap_whole(staging, folder)
    finally:
        shutil.rmtree(staging, ignore_errors=True)
    return total


def table_bytes(env, table: str) -> bytes:
    """One extracted game table's bytes; raises Refused when extract_tables.py has not written it."""
    path = extract_tables.table_folder(env) / (table + ".tbl")
    if not path.is_file():
        raise Refused("no %s.tbl in %s; run python3.13 -I scripts/setup/extract_tables.py" % (table, path.parent))
    return path.read_bytes()


def main(arguments: Sequence[str]) -> int:
    if "WILDSTAR_CLIENT_EXE" not in os.environ:
        print("WILDSTAR_CLIENT_EXE is not set: add it to env.sh (GENESIS_HOME/env.sh), as ./setup-check says")
        return 1
    if arguments and (len(arguments) != 2 or arguments[0] != "--also"):
        print("usage: terrain_extract.py [--also FILE]")
        return 1
    started = time.monotonic()
    try:
        places = listed_places(Path(arguments[1])) if arguments else []
        folder = terrain_folder(os.environ)
        patch = extract_tables.patch_folder(os.environ)
        index = (patch / extract_tables.INDEX_NAME).read_bytes()
        extract_tables.require_target_build(index)
        tables = {table: table_bytes(os.environ, table) for table in TABLES}
        assets = world_assets(tables["World"])
        circles, circles_without_row = quest_circles(tables["QuestObjective"], tables["Quest2"], tables["WorldLocation2"])
        listed = {f.path: f for f in extract_tables.read_index(index) if f.path.startswith("Map/") and f.path.endswith(".area")}
        squares = spawn_squares(spawn_database(os.environ))
        wanted, counts, no_file = wanted_files(squares, circles, assets, listed, places)
        if not wanted:
            raise Refused("the spawn table and the quest circles name no area file the index lists")
        build = extract_tables.TARGET_BUILD
        counts["circle ids with no WorldLocation2 row"] = len(circles_without_row)
        left_out = ", ".join("%s: %d" % item for item in counts.items())
        if is_current(folder, build, wanted, no_file):
            print("current: %d files in %s (%s)" % (len(wanted), folder, left_out))
            return 0
        written = extract(patch, folder, wanted, no_file, build)
    except (Refused, extract_tables.Corrupt) as refused:
        print("refused: %s" % refused)
        return 1
    print("extracted %d files, %d bytes into %s in %.1f seconds (%s)" % (len(wanted), written, folder, time.monotonic() - started, left_out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
