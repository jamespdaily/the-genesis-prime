"""The props of the built dungeons whose model can open, and the floors the client's files give at a place.

    python3.13 -I scripts/data/dungeon_scan.py                          writes test/fixture/dungeon_props.tsv
    python3.13 -I scripts/data/dungeon_scan.py list WORLD [WORLD]       prints that list for the worlds given
    python3.13 -I scripts/data/dungeon_scan.py floors WORLD X,Z [X,Z]   prints the floor heights at each place

Run with ~/.genesis-prime/env.sh read (WILDSTAR_CLIENT_EXE names the client, whose Patch folder holds
ClientData.index and ClientData.archive) and with the client's game tables extracted
(scripts/setup/extract_tables.py), for World.tbl. A ClientData.index of any build but 16042 is refused.

The list: one row per prop of a world of WORLDS whose model holds more than one collision shape. Its columns are
the world, the prop's active prop id, the model's file name and the prop's place; the rows are in world, model
and id order. Whether a model is a door is a person's call, kept by test/data/world/dungeon_event_test.gleam,
which fails on a model the list holds and nobody sorted.

A model with more than one shape can open or change: it names the shape of each animation (`model.m3.collision_states`).

The props are those of the map's area files ('PROp' records, a row's parent rows placing it) and those of each
layout a prop places (the file '<layout>.<n>.dgn'), whose active prop id is (row id << 32) | the layout prop's id
(`layout_file.props`).

The floors are the surfaces over the place that a body can stand on: of the area files' ground, of the structures
and layouts the props place, and of each solid model prop's shape in its idle animation, a door's shut one. A
building with the layout number NO_LAYOUT places no layout. A prop whose row marks it passable (`0x1403757e0`) has
none. A floor is no steeper than FLOOR_SLOPE allows and faces up; the next surface above it, if any, faces down, a
ceiling. One that faces up may be a ceiling too, drawn from one side, so the floor stands unless that surface is the
ground or less than HEADROOM above it, or the nearest surface below the floor faces down: then the place is inside a
solid body, rock, a slab or a stair. A surface that faces both ways at one height, a leaf or a cloth, bounds no body.
Guess: a triangle's winding gives the way it faces, as it does for the ground and the floors under the client's own
places in the built dungeons. Whether a walk reaches a floor is not told, and a prop whose row names another start
animation is read in its idle one.

The script refuses a model, layout or structure it cannot read, naming it, and writes no list. The floor scan
alone passes over a model the client's index does not list: it is named and has no shape (`shapes_by_model`).
"""

import math
import os
import re
import struct
import sys
from pathlib import Path
from typing import NamedTuple

REPOSITORY = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(REPOSITORY / ".claude" / "skills" / "decoding-the-client" / "scripts"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "setup"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "data"))

import extract_tables  # noqa: E402
import terrain_extract  # noqa: E402
from decompiled import Refused  # noqa: E402

WORLDS = (382, 1232, 1263, 1271, 1336, 3180)  # the built dungeons and expeditions
LIST = REPOSITORY / "test" / "fixture" / "dungeon_props.tsv"
HEADER = "world\tprop\tmodel\tx\ty\tz\n"
PROP_TAG = 0x50524F70  # an area file's 'PROp' record, the props it places
PROP_ROW = 104
LAYOUT_ROWS_AT = 48
LAYOUT_ROW = 128
MODEL_MAGIC = b"LDOM"
SHAPES_AT = 0x490
SHAPE_NAMES_AT = 0x4A0  # which shape each animation takes
IDLE = 1118  # the ModelSequence a prop starts in, AP_State0_Idle: a door's shut pose
PASSABLE = 0x40  # the bit of a prop row's flags word that lets a player through
# A model a prop names and the client's index lacks (a placeholder door of Skullcano): it has no
# shape, so its props are left out, of no list and barring nothing, a marked guess.
ABSENT = ("art/prop/placeholder/gry_marauder_door_000.m3",)
MODEL_DATA_AT = 0x630
SHAPE_ROW = 64
STRUCTURE_MAGIC = b"FEDS"
STRUCTURE_INDEX_MAGIC = b"FEDI"  # a root file that only names its sectors, and holds no triangle
STRUCTURE_COUNTS_AT = 0x38
STRUCTURE_DATA_AT = 0x1B0
SOLID = 0x2  # the bit of a structure triangle's flags the player's movement meets (`structure_file.collision_flags`)
FLOOR_SLOPE = 0.6  # the least share of a triangle's normal that points up for it to be a floor, a marked guess
SHEET = 0.05  # two surfaces that face opposite ways within this height are one thin sheet, a marked guess
HEADROOM = 2.0  # the room a body needs over its floor, a marked guess
NO_LAYOUT = 0xFFFFFFFF  # the layout number of a building that places no layout
# How far around a place `props_near` looks, marked guesses: the area files within AREAS_NEAR, and of their props
# those within PROPS_NEAR on the ground, a building (.dgn) within BUILDINGS_NEAR, and HEIGHT_NEAR in height.
AREAS_NEAR = 250.0
PROPS_NEAR = 250.0
BUILDINGS_NEAR = 450.0
HEIGHT_NEAR = 150.0


class Transform(NamedTuple):
    """A scale, a rotation (quaternion x, y, z, w) and a place, applied in that order."""

    scale: float
    rotation: tuple[float, float, float, float]
    place: tuple[float, float, float]


class Prop(NamedTuple):
    """A prop: its id, the model's path (lower case, forward slashes), the layout number of a layout's row, the
    transforms that place it, its own first and then each parent's, and whether a player passes through it."""

    id: int
    model: str
    layout: int
    chain: tuple[Transform, ...]
    passable: bool


def _text(data: bytes, at: int, name: str) -> str:
    """The UTF-16 text of `data` at `at` to its ending zero, lower case with forward slashes."""
    end = at
    while data[end : end + 2] != b"\0\0":
        end += 2
        if end >= len(data):
            raise extract_tables.Corrupt(name, "a name runs past the end")
    return data[at:end].decode("utf-16-le").replace("\\", "/").lower()


def area_props(name: str, data: bytes) -> list[Prop]:
    """The props of one area file's 'PROp' record. A row with no model (a group) is no prop, and places its
    children."""
    found: list[Prop] = []
    for tag, body in terrain_extract.area_records(name, data):
        if tag == PROP_TAG:
            (count,) = struct.unpack_from("<I", body, 0)
            rows = {}
            for number in range(count):
                row = 4 + number * PROP_ROW
                rows[struct.unpack_from("<I", body, row)[0]] = row
            for row in rows.values():
                (model_at,) = struct.unpack_from("<I", body, row + 20)
                if not model_at:
                    continue
                chain = []
                parent: int | None = row
                while parent is not None:
                    scale, *rest = struct.unpack_from("<8f", body, parent + 28)
                    chain.append(Transform(scale, tuple(rest[:4]), tuple(rest[4:])))  # type: ignore[arg-type]
                    parent = rows.get(struct.unpack_from("<I", body, parent + 4)[0])
                prop_id, layout = struct.unpack_from("<II", body, row + 92)
                (flags,) = struct.unpack_from("<I", body, row + 68)
                found.append(Prop(prop_id, _text(body, model_at, name), layout, tuple(chain), bool(flags & PASSABLE)))
    return found


def layout_props(name: str, data: bytes, placed_by: Prop) -> list[Prop]:
    """The props of a layout file (`layout_file.props`), placed by the prop `placed_by`."""
    (count,) = struct.unpack_from("<I", data, 8)
    names_at = LAYOUT_ROWS_AT + count * LAYOUT_ROW
    if names_at > len(data):
        raise extract_tables.Corrupt(name, "%d rows run past the end" % count)
    found = []
    for number in range(count):
        row = LAYOUT_ROWS_AT + number * LAYOUT_ROW
        row_id, flags = struct.unpack_from("<II", data, row)
        (name_at,) = struct.unpack_from("<Q", data, row + 16)
        (scale,) = struct.unpack_from("<f", data, row + 48)
        place = struct.unpack_from("<3f", data, row + 64)
        rotation = struct.unpack_from("<4f", data, row + 80)
        own = Transform(scale or 1.0, rotation, place)
        model = _text(data, names_at + name_at, name)
        found.append(Prop((row_id << 32) | placed_by.id, model, 0, (own,) + placed_by.chain, bool(flags & PASSABLE)))
    return found


Mesh = tuple[list[tuple[float, float, float]], list[int]]


def collision_shapes(name: str, data: bytes) -> list[Mesh]:
    """A model file's collision shapes (the module doc), each as its vertices and triangle indices."""

    def refuse(reason: str):
        raise extract_tables.Corrupt(name, reason)

    if len(data) < MODEL_DATA_AT or data[:4] != MODEL_MAGIC:
        refuse("is not a model file")
    count, offset = struct.unpack_from("<QQ", data, SHAPES_AT)
    rows_at = MODEL_DATA_AT + offset
    data_at = rows_at + SHAPE_ROW * count
    if count >= 200 or data_at > len(data):
        refuse("its %d collision shapes run past the end" % count)
    shapes = []
    for number in range(count):
        vertex_count, vertex_at, index_count, index_at = struct.unpack_from("<4Q", data, rows_at + SHAPE_ROW * number + 16)
        if data_at + vertex_at + 12 * vertex_count > len(data) or data_at + index_at + 4 * index_count > len(data):
            refuse("collision shape %d runs past the end" % number)
        vertices = [struct.unpack_from("<3f", data, data_at + vertex_at + 12 * i) for i in range(vertex_count)]
        indices = list(struct.unpack_from("<%dI" % index_count, data, data_at + index_at))
        shapes.append((vertices, indices))
    return shapes


def idle_shape(name: str, data: bytes) -> int:
    """Which of a model file's collision shapes a prop takes in its idle animation: the first when it names none."""
    count, _, offset = struct.unpack_from("<IIQ", data, SHAPE_NAMES_AT)
    if MODEL_DATA_AT + offset + 4 * count > len(data):
        raise extract_tables.Corrupt(name, "its %d animations' shapes run past the end" % count)
    return dict(struct.iter_unpack("<HH", data[MODEL_DATA_AT + offset :][: 4 * count])).get(IDLE, 0)


def structure_mesh(name: str, data: bytes) -> Mesh:
    """A structure file's (.i3) triangles that stop a player, none for a root file that only names its sectors."""
    if data[:4] == STRUCTURE_INDEX_MAGIC:
        return [], []
    if len(data) < STRUCTURE_DATA_AT or data[:4] != STRUCTURE_MAGIC:
        raise extract_tables.Corrupt(name, "is not a structure file")
    vertex_count, vertex_at, _, _, index_count, index_at, flag_count, flag_at = struct.unpack_from(
        "<8Q", data, STRUCTURE_COUNTS_AT
    )
    if STRUCTURE_DATA_AT + max(vertex_at + 12 * vertex_count, index_at + 4 * index_count, flag_at + 2 * flag_count) > len(data):
        raise extract_tables.Corrupt(name, "its triangles run past the end")
    vertices = [struct.unpack_from("<3f", data, STRUCTURE_DATA_AT + vertex_at + 12 * i) for i in range(vertex_count)]
    indices = struct.unpack_from("<%dI" % index_count, data, STRUCTURE_DATA_AT + index_at)
    flags = struct.unpack_from("<%dH" % flag_count, data, STRUCTURE_DATA_AT + flag_at)
    return vertices, [i for t in range(flag_count) if flags[t] & SOLID for i in indices[3 * t : 3 * t + 3]]


def placed(vertices: list[tuple[float, float, float]], chain: tuple[Transform, ...]) -> list[tuple[float, float, float]]:
    """The vertices scaled, turned and moved by each transform of the chain in turn."""
    for scale, (x, y, z, w), (px, py, pz) in chain:
        moved = []
        for ux, uy, uz in vertices:
            ux, uy, uz = ux * scale, uy * scale, uz * scale
            tx, ty, tz = 2 * (y * uz - z * uy), 2 * (z * ux - x * uz), 2 * (x * uy - y * ux)
            moved.append(
                (
                    ux + w * tx + y * tz - z * ty + px,
                    uy + w * ty + z * tx - x * tz + py,
                    uz + w * tz + x * ty - y * tx + pz,
                )
            )
        vertices = moved
    return vertices


class Surface(NamedTuple):
    """A surface over a place: its height, whether it faces up, whether it is level enough to stand on, and the
    file it is of ('ground' for the area files')."""

    height: float
    up: bool
    level: bool
    model: str


def surfaces_of(mesh: Mesh, model: str, x: float, z: float) -> list[Surface]:
    """The mesh's surfaces at (x, z), each once: a place on the edge of two triangles is in both."""
    vertices, indices = mesh
    found = set()
    for at in range(0, len(indices) - 2, 3):
        a, b, c = (vertices[indices[at + i]] for i in range(3))
        det = (b[2] - c[2]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[2] - c[2])
        if abs(det) < 1e-7:
            continue
        first = ((b[2] - c[2]) * (x - c[0]) + (c[0] - b[0]) * (z - c[2])) / det
        second = ((c[2] - a[2]) * (x - c[0]) + (a[0] - c[0]) * (z - c[2])) / det
        if first < -1e-6 or second < -1e-6 or first + second > 1.000001:
            continue
        u = [b[i] - a[i] for i in range(3)]
        v = [c[i] - a[i] for i in range(3)]
        normal = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
        level = abs(normal[1]) >= FLOOR_SLOPE * math.hypot(*normal)
        height = round(first * a[1] + second * b[1] + (1 - first - second) * c[1], 3)
        found.add(Surface(height, normal[1] > 0, level, model))
    return list(found)


def standable(surfaces: list[Surface]) -> list[tuple[float, str]]:
    """The floors among the surfaces over one place (the module doc), as height and file, lowest first."""
    solid = [
        one
        for one in sorted(surfaces)
        if not any(other.up != one.up and abs(other.height - one.height) < SHEET for other in surfaces)
    ]
    floors = []
    for number, one in enumerate(solid):
        if not (one.up and one.level):
            continue
        above = solid[number + 1] if number + 1 < len(solid) else None
        if above is not None and above.up:
            inside = number > 0 and not solid[number - 1].up
            if inside or above.model == "ground" or above.height - one.height < HEADROOM:
                continue
        floors.append((one.height, one.model))
    return floors


def ground_height(heights: bytes, x: float, z: float) -> float | None:
    """The ground at (x, z) in a .heights file's bytes (terrain_extract), None for a hole or no chunk."""
    chunk_x, chunk_z = math.floor(x / 32), math.floor(z / 32)
    slot = (chunk_z % 16) * 16 + chunk_x % 16
    if not heights[slot // 8] >> (slot % 8) & 1:
        return None
    at = terrain_extract.MASK_SIZE + slot * terrain_extract.LAYER_SIZE
    layer = heights[at : at + terrain_extract.LAYER_SIZE]
    if layer == terrain_extract.DEFAULT_LAYER:
        return None
    fraction_x, fraction_z = (x / 32 - chunk_x) * 16, (z / 32 - chunk_z) * 16
    column, row = min(int(fraction_x), 15), min(int(fraction_z), 15)
    corner = (row + 1) * 38 + (column + 1) * 2
    words = [struct.unpack_from("<H", layer, q)[0] for q in (corner, corner + 2, corner + 38, corner + 40)]
    if words[0] & 0x8000:
        return None
    low_left, low_right, high_left, high_right = ((word & 0x7FFF) * 4096 / 32767 - 2048 for word in words)
    a, b = fraction_x - column, fraction_z - row
    return low_left * (1 - a) * (1 - b) + low_right * a * (1 - b) + high_left * (1 - a) * b + high_right * a * b


class Client:
    """The client's files by lower-case path, read on demand and kept. `files` maps a path to its index
    entry; `read` takes {path: entry} and yields (path, bytes), as extract_tables.archive_contents does."""

    def __init__(self, files: dict, read):
        self.files = files
        self.read = read
        self.kept: dict[str, bytes] = {}

    def fetch(self, paths) -> dict[str, bytes]:
        absent = [path for path in paths if path not in self.files]
        if absent:
            raise extract_tables.Corrupt(absent[0], "the client's index does not list it")
        entries = {self.files[path].path: self.files[path] for path in paths if path not in self.kept}
        if entries:
            for path, data in self.read(entries):
                self.kept[path.replace("\\", "/").lower()] = data
        return {path: self.kept[path] for path in paths}


def structures_of(client: Client, model: str) -> list[str]:
    """The structure files a .i3 or .dgn prop draws: of the files in its folder, those of the longest
    structure name its own name starts with."""
    folder, file = model.rsplit("/", 1)
    stem = file.rsplit(".", 1)[0]
    names = {}
    for path in client.files:
        if path.endswith(".i3") and path.rsplit("/", 1)[0] == folder:
            name = path.rsplit("/", 1)[1][:-3].split(".sector")[0]
            if stem.startswith(name):
                names.setdefault(name, []).append(path)
    if not names:
        return []
    paths = sorted(names[max(names, key=len)])
    sectors = [path for path in paths if ".sector" in path]
    return sectors or paths


def _area_folder(asset: str) -> str:
    return asset.replace("\\", "/").lower()


def _placed_by_areas(client: Client, areas: list[str]) -> list[Prop]:
    """The props of the area files, one per id."""
    found: dict[int, Prop] = {}
    for path, data in client.fetch(areas).items():
        for prop in area_props(path, data):
            found[prop.id] = prop
    return list(found.values())


def _with_layouts(client: Client, props: list[Prop]) -> list[Prop]:
    """The props and those of the layouts they place, one per id."""
    found = {prop.id: prop for prop in props}
    placing = [
        (prop, "%s.%d.dgn" % (prop.model[:-4], prop.layout))
        for prop in props
        if prop.model.endswith(".dgn") and prop.layout != NO_LAYOUT
    ]
    layouts = client.fetch([layout for _, layout in placing])
    for prop, layout in placing:
        for inner in layout_props(layout, layouts[layout], prop):
            found[inner.id] = inner
    return [prop for prop in found.values() if prop.model not in ABSENT]


def world_props(client: Client, asset: str) -> list[Prop]:
    """Every prop of the world's area files and of the layouts they place, one per id. The area files are the
    squares '<name>.<row><column>.area' (`terrain_extract.area_path`): a '_low' file beside them is none."""
    folder = _area_folder(asset)
    square = re.compile(re.escape("%s/%s." % (folder, folder.rsplit("/", 1)[-1])) + r"[0-9a-f]{4}\.area")
    areas = sorted(path for path in client.files if square.fullmatch(path))
    return _with_layouts(client, _placed_by_areas(client, areas))


def props_near(client: Client, asset: str, place: tuple[float, float, float]) -> list[Prop]:
    """The props of the world's area files that stand near the place, and of the layouts those place."""
    x, y, z = place
    steps = (-AREAS_NEAR, 0.0, AREAS_NEAR)
    cells = {terrain_extract.cell(x + east, z + south) for east in steps for south in steps}
    areas = sorted(terrain_extract.area_path(_area_folder(asset), row, column) for row, column in cells)
    near = []
    for prop in _placed_by_areas(client, [path for path in areas if path in client.files]):
        at_x, at_y, at_z = placed([(0.0, 0.0, 0.0)], prop.chain)[0]
        reach = BUILDINGS_NEAR if prop.model.endswith(".dgn") else PROPS_NEAR
        if math.hypot(at_x - x, at_z - z) < reach and abs(at_y - y) < HEIGHT_NEAR:
            near.append(prop)
    return _with_layouts(client, near)


def shapes_by_model(client: Client, props: list[Prop], name_absent: bool = False) -> dict[str, list[Mesh]]:
    """The collision shapes of each .m3 model the props name. A model the client's index does not list is
    refused; with `name_absent` it has none, so its props are no floor, a marked guess, and it is named on
    stderr."""
    models = sorted({prop.model for prop in props if prop.model.endswith(".m3")})
    absent = [path for path in models if path not in client.files] if name_absent else []
    for path in absent:
        print("no model in the client's index, so no shape: %s" % path, file=sys.stderr)
    held = client.fetch([path for path in models if path not in absent])
    return dict.fromkeys(absent, []) | {path: collision_shapes(path, data) for path, data in held.items()}


def listed(client: Client, assets: dict[int, str]) -> str:
    """The list's text for the worlds of `assets`, by world id."""
    rows = []
    for world, asset in sorted(assets.items()):
        props = world_props(client, asset)
        shapes = shapes_by_model(client, props)
        for prop in props:
            if len(shapes.get(prop.model, [])) > 1:
                x, y, z = placed([(0.0, 0.0, 0.0)], prop.chain)[0]
                rows.append((world, prop.model.rsplit("/", 1)[1], prop.id, x, y, z))
    return HEADER + "".join("%d\t%d\t%s\t%.2f\t%.2f\t%.2f\n" % (w, i, m, x, y, z) for w, m, i, x, y, z in sorted(rows))


def listed_worlds(client: Client, assets: dict[int, str], worlds: list[str]) -> str:
    """The list's text for the worlds given, by their World ids; refuses a world the client lacks."""
    wanted = {}
    for world in worlds:
        if int(world) not in assets:
            raise extract_tables.Corrupt("World " + world, "the client has no such world")
        wanted[int(world)] = assets[int(world)]
    return listed(client, wanted)


class Scene:
    """What a floor can be on in one world: the triangles of its props that stop a player, and its ground. `props` limits it to
    those props, every prop of the world when none are given. `name_absent` as for `shapes_by_model`."""

    def __init__(self, client: Client, asset: str, props: list[Prop] | None = None, name_absent: bool = False):
        self.client = client
        self.asset = _area_folder(asset)
        if props is None:
            props = world_props(client, asset)
        shapes = shapes_by_model(client, props, name_absent)
        self.meshes: list[tuple[str, Mesh, tuple[float, float, float, float]]] = []
        drawn = {model: structures_of(client, model) for model in {p.model for p in props if not p.model.endswith(".m3")}}
        files = client.fetch(sorted({path for paths in drawn.values() for path in paths}))
        structures = {path: structure_mesh(path, data) for path, data in files.items()}
        for prop in props:
            if prop.model.endswith(".m3"):
                if shapes[prop.model] and not prop.passable:
                    shape = idle_shape(prop.model, client.fetch([prop.model])[prop.model])
                    self._add(prop.model, shapes[prop.model][shape], prop.chain)
                continue
            for path in drawn[prop.model]:
                self._add(path, structures[path], prop.chain)
        self.ground: dict[str, bytes | None] = {}

    def _add(self, model: str, mesh: Mesh, chain: tuple[Transform, ...]):
        """Keeps the mesh placed by the chain, with the box of x and z it covers."""
        vertices, indices = mesh
        if not indices:
            return
        vertices = placed(vertices, chain)
        xs, zs = [v[0] for v in vertices], [v[2] for v in vertices]
        self.meshes.append((model, (vertices, indices), (min(xs), max(xs), min(zs), max(zs))))

    def ground_at(self, x: float, z: float) -> float | None:
        row, column = terrain_extract.cell(x, z)
        path = terrain_extract.area_path(self.asset, row, column)
        if path not in self.ground:
            found = path in self.client.files
            self.ground[path] = terrain_extract.heights_of_area(path, self.client.fetch([path])[path]) if found else None
        heights = self.ground[path]
        return None if heights is None else ground_height(heights, x, z)

    def floors(self, x: float, z: float) -> list[tuple[float, str]]:
        """Each floor at (x, z) that a body can stand on (the module doc) as its height and the file it is of
        ('ground' for the area files'), lowest first."""
        found = [
            surface
            for model, mesh, (low_x, high_x, low_z, high_z) in self.meshes
            if low_x <= x <= high_x and low_z <= z <= high_z
            for surface in surfaces_of(mesh, model, x, z)
        ]
        ground = self.ground_at(x, z)
        if ground is not None:
            found.append(Surface(ground, True, True, "ground"))
        return standable(found)


def client_of(env) -> tuple[Client, dict[int, str]]:
    """The installed client's files and its worlds' asset paths."""
    patch = extract_tables.patch_folder(env)
    index = (patch / extract_tables.INDEX_NAME).read_bytes()
    extract_tables.require_target_build(index)
    files = {file.path.replace("\\", "/").lower(): file for file in extract_tables.read_index(index)}
    table = terrain_extract.table_bytes(env, "World")
    archive = patch / "ClientData.archive"
    client = Client(files, lambda wanted: extract_tables.archive_contents(archive, wanted))
    return client, terrain_extract.world_assets(table)


def main(arguments: list[str]) -> int:
    if "WILDSTAR_CLIENT_EXE" not in os.environ:
        print("WILDSTAR_CLIENT_EXE is not set: add it to env.sh (GENESIS_HOME/env.sh), as ./setup-check says")
        return 1
    try:
        client, assets = client_of(os.environ)
        if arguments[:1] == ["floors"] and len(arguments) > 2:
            scene = Scene(client, assets[int(arguments[1])], name_absent=True)
            for place in arguments[2:]:
                x, z = (float(part) for part in place.split(","))
                print(place, " ".join("%.2f:%s" % (h, m.rsplit("/", 1)[-1]) for h, m in scene.floors(x, z)))
            return 0
        if arguments[:1] == ["list"] and len(arguments) > 1:
            print(listed_worlds(client, assets, arguments[1:]), end="")
            return 0
        if arguments:
            print(__doc__)
            return 2
        text = listed(client, {world: assets[world] for world in WORLDS})
    except (Refused, extract_tables.Corrupt) as refused:
        print("refused: %s" % refused)
        return 1
    LIST.write_text(text)
    print("wrote %d props to %s" % (text.count("\n") - 1, LIST))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
