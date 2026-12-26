"""The floor under each creature of the hidden caves, from the client's cave models, and whether a walk from the
cave's arrival place reaches it.

    python3.13 -I scripts/data/cave_floors.py [DATABASE]    writes test/fixture/cave_floors.tsv

Run with ~/.genesis-prime/env.sh read (WILDSTAR_CLIENT_EXE names the client; PGHOST, PGPORT and PGUSER the
Postgres), with the client's game tables extracted (scripts/setup/extract_tables.py), for World.tbl and
WorldLocation2.tbl, and with DATABASE (default genesis_play) holding every migration of priv/migrations: the
creatures' places are read from it. A ClientData.index of any build but 16042 is refused.

The list: one row per creature of a cave's event: its event, number, x, z, the height of its floor, the name of the
file it stands on, and whether the walk reaches it ('yes' or 'no'). A creature with no floor has 'none' for the
height and the file.

The floors are those `dungeon_scan.py` gives, among the props near the arrival place (`dungeon_scan.props_near`),
less those with an underside within HEADROOM above. The ground is not read: a cave lies under it. A model's top
(.m3) is a creature's floor only up to PROP_TOP above a surface of a room (.i3) at that place. A creature's floor is,
of those at its x and z that the walk reaches, the one nearest its stored height, and with none reached the nearest
of all.

The walk goes from the highest floor under the arrival place, no farther than FAR, by moves of one STEP east,
south or both. It takes a neighbour's floor when the way there is no steeper than FLOOR_SLOPE of `dungeon_scan.py`
and no triangle crosses the line between the two at CHEST above them. Its grid is laid four times, at the arrival
place and half a step east, south and both of it, so that no way is missed for where one grid's lines fall. STEP,
FAR, HEADROOM, CHEST and PROP_TOP are marked guesses.

The script refuses a file it cannot read and an arrival place with no floor under it, naming it, and writes no
list.
"""

import itertools
import math
import os
import sys
from collections import defaultdict
from pathlib import Path
from typing import NamedTuple

REPOSITORY = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(REPOSITORY / ".claude" / "skills" / "decoding-the-client" / "scripts"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "setup"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "data"))

import dungeon_scan  # noqa: E402
import extract_tables  # noqa: E402
import terrain_extract  # noqa: E402
from decompiled import Refused  # noqa: E402

LIST = REPOSITORY / "test" / "fixture" / "cave_floors.tsv"
HEADER = "event\tunit\tx\tz\tfloor\tmodel\treached\n"
STEP = 1.5  # the length of one move of the walk east or south
HALF = STEP / 2  # how far apart the four grids lie
FAR = 230.0  # how far from the arrival place the walk goes
HEADROOM = 2.0  # the room a body needs over its floor
CHEST = 1.5  # the height over two floors at which the way between them is tried
PROP_TOP = 3.0  # how far over a room's surface a model's top is still a floor
# A floor's rise over one length along the ground at the steepest.
RISE = math.sqrt(1 / dungeon_scan.FLOOR_SLOPE**2 - 1)
BIN = 4.0  # the side of the squares the triangles are sorted into, longer than one move of the walk

Point = tuple[float, float, float]
ARRIVALS = (
    "select u.public_event_id, u.unit_number, s.world_id, e.arrival_world_location2_id, u.x, u.y, u.z"
    " from content.public_event_unit u join content.cave_entrance e using (public_event_id)"
    " join content.spawn s on s.id = e.cave_spawn_id"
)


class Creature(NamedTuple):
    """One creature of a cave's event: its event and number, its world, its cave's arrival place and its place."""

    event: int
    unit: int
    world: int
    arrival: Point
    x: float
    y: float
    z: float


def _square(value: float) -> int:
    return math.floor(value / BIN)


Box = tuple[Point, Point]  # the least and the greatest corner of what holds some points


def _box(points) -> Box:
    return tuple(map(min, *points)), tuple(map(max, *points))  # type: ignore[return-value]


def _overlap(one: Box, other: Box) -> bool:
    return all(one[0][i] <= other[1][i] and other[0][i] <= one[1][i] for i in range(3))


def _crosses(start: Point, end: Point, corners: list[Point]) -> bool:
    """Whether the line from start to end crosses the triangle."""
    a, b, c = corners
    way = [end[i] - start[i] for i in range(3)]
    first = [b[i] - a[i] for i in range(3)]
    second = [c[i] - a[i] for i in range(3)]

    def cross(u, v):
        return (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])

    def dot(u, v):
        return u[0] * v[0] + u[1] * v[1] + u[2] * v[2]

    side = cross(way, second)
    det = dot(first, side)
    if abs(det) < 1e-9:
        return False
    offset = [start[i] - a[i] for i in range(3)]
    u = dot(offset, side) / det
    if not 0 <= u <= 1:
        return False
    turned = cross(offset, first)
    v = dot(way, turned) / det
    return v >= 0 and u + v <= 1 and 0 <= dot(second, turned) / det <= 1


class Cave:
    """A cave's triangles, sorted into squares of x and z."""

    def __init__(self, meshes: list[tuple[str, dungeon_scan.Mesh]]):
        self.squares: dict[tuple[int, int], list[tuple[str, list[Point], Box]]] = defaultdict(list)
        for model, (vertices, indices) in meshes:
            for at in range(0, len(indices) - 2, 3):
                corners = [vertices[indices[at + i]] for i in range(3)]
                low, high = box = _box(corners)
                for i in range(_square(low[0]), _square(high[0]) + 1):
                    for j in range(_square(low[2]), _square(high[2]) + 1):
                        self.squares[i, j].append((model, corners, box))
        self.known: dict[tuple[float, float], list[tuple[float, str]]] = {}

    def surfaces(self, x: float, z: float) -> list[dungeon_scan.Surface]:
        near = self.squares.get((_square(x), _square(z)), [])
        return list(
            {
                surface
                for model, corners, _ in near
                for surface in dungeon_scan.surfaces_of((corners, [0, 1, 2]), model, x, z)
            }
        )

    def floors(self, x: float, z: float) -> list[tuple[float, str]]:
        """The floors at (x, z) with room for a body, as height and file."""
        if (x, z) not in self.known:
            surfaces = self.surfaces(x, z)
            undersides = [surface.height for surface in surfaces if not surface.up]
            self.known[x, z] = [
                (height, model)
                for height, model in dungeon_scan.standable(surfaces)
                if not any(height + dungeon_scan.SHEET <= under < height + HEADROOM for under in undersides)
            ]
        return self.known[x, z]

    def blocked(self, start: Point, end: Point) -> bool:
        """Whether a triangle crosses the line, which is shorter than a square's side."""
        middle = ((start[0] + end[0]) / 2, 0.0, (start[2] + end[2]) / 2)
        squares = {(_square(x), _square(z)) for x, _, z in (start, middle, end)}
        line = _box((start, end))
        return any(
            _overlap(line, box) and _crosses(start, end, corners)
            for square in squares
            for _, corners, box in self.squares.get(square, [])
        )


class Walk:
    """Where a walk from the arrival place gets: the floors it reaches at each point of its grids, which lie
    HALF apart."""

    def __init__(self, cave: Cave, arrival: Point):
        """Raises Refused for an arrival place with no floor under it."""
        self.cave = cave
        self.x, height, self.z = arrival
        under = [floor for floor, _ in cave.floors(self.x, self.z) if floor <= height + CHEST]
        if not under:
            raise Refused("no floor under the arrival place %.2f %.2f %.2f" % arrival)
        first = max(under)
        self.reached: dict[tuple[int, int], set[float]] = defaultdict(set)
        self.reached[0, 0].add(first)
        todo = [(0, 0, first)]
        # One move of half a step starts each of the other three grids.
        todo += self._move(0, 0, first, ((1, 0), (0, 1), (1, 1)))
        steps = [(2 * east, 2 * south) for east, south in itertools.product((-1, 0, 1), repeat=2) if east or south]
        while todo:
            todo += self._move(*todo.pop(), steps)

    def _point(self, i: int, j: int) -> tuple[float, float]:
        return self.x + i * HALF, self.z + j * HALF

    def _move(self, i: int, j: int, floor: float, ways) -> list[tuple[int, int, float]]:
        """The floors first reached by one move from `floor` at (i, j) along each of `ways`, in grid places."""
        found = []
        here = self._point(i, j)
        for east, south in ways:
            there = self._point(i + east, j + south)
            if math.hypot(there[0] - self.x, there[1] - self.z) > FAR:
                continue
            for other, _ in self.cave.floors(*there):
                if other in self.reached.get((i + east, j + south), ()):
                    continue
                if abs(other - floor) > RISE * HALF * math.hypot(east, south):
                    continue
                if self.cave.blocked((here[0], floor + CHEST, here[1]), (there[0], other + CHEST, there[1])):
                    continue
                self.reached[i + east, j + south].add(other)
                found.append((i + east, j + south, other))
        return found

    def reaches(self, x: float, y: float, z: float) -> bool:
        """Whether the floor at (x, y, z) lies within a step of a reached point, with nothing between them."""
        column, row = round((x - self.x) / HALF), round((z - self.z) / HALF)
        for i, j in itertools.product(range(column - 2, column + 3), range(row - 2, row + 3)):
            px, pz = self._point(i, j)
            away = math.hypot(px - x, pz - z)
            if away > STEP:
                continue
            for floor in self.reached.get((i, j), ()):
                if abs(floor - y) <= RISE * max(away, STEP / 3) and not self.cave.blocked(
                    (px, floor + CHEST, pz), (x, y + CHEST, z)
                ):
                    return True
        return False


def floor_of(cave: Cave, walk: Walk, x: float, y: float, z: float) -> tuple[float, str, bool] | None:
    """The floor of a creature at (x, y, z) (the module doc) as height, file and whether the walk reaches it."""
    rooms = [surface.height for surface in cave.surfaces(x, z) if surface.up and surface.model.endswith(".i3")]
    found = [
        (not walk.reaches(x, height, z), abs(height - y), height, model)
        for height, model in cave.floors(x, z)
        if not model.endswith(".m3") or any(0 <= height - room <= PROP_TOP for room in rooms)
    ]
    if not found:
        return None
    unreached, _, height, model = min(found)
    return height, model, not unreached


def listed(client: dungeon_scan.Client, creatures: list[Creature], assets: dict[int, str]) -> str:
    """The list's text for the creatures, by event and number."""
    rows = []
    for event, of_event in itertools.groupby(sorted(creatures), key=lambda creature: creature.event):
        units = list(of_event)
        asset, arrival = assets[units[0].world], units[0].arrival
        scene = dungeon_scan.Scene(client, asset, dungeon_scan.props_near(client, asset, arrival))
        cave = Cave([(model, mesh) for model, mesh, _ in scene.meshes])
        walk = Walk(cave, arrival)
        for creature in units:
            found = floor_of(cave, walk, creature.x, creature.y, creature.z)
            height, model, reached = ("none", "none", False)
            if found:
                height, model, reached = "%.2f" % found[0], found[1].rsplit("/", 1)[-1], found[2]
            answer = "yes" if reached else "no"
            rows.append("%d\t%d\t%.4f\t%.4f\t%s\t%s\t%s\n" % (event, creature.unit, creature.x, creature.z, height, model, answer))
    return HEADER + "".join(rows)


def stored_creatures(env, database: str) -> list[Creature]:
    """The caves' creatures as the database places them, each with its cave's arrival place (WorldLocation2)."""
    rows = terrain_extract.query_rows(database, ARRIVALS, "the caves' creatures")
    wanted = {int(row[3]) for row in rows}
    table = terrain_extract.table_bytes(env, "WorldLocation2")
    columns = {"ID": 3, "position0": 4, "position1": 4, "position2": 4}
    arrivals = {
        row["ID"]: (row["position0"], row["position1"], row["position2"])
        for row in terrain_extract.table_rows(table, "WorldLocation2.tbl", columns)
        if row["ID"] in wanted
    }
    absent = sorted(wanted - set(arrivals))
    if absent:
        raise Refused("WorldLocation2.tbl has no row %s" % absent)
    return [
        Creature(int(event), int(unit), int(world), arrivals[int(arrival)], float(x), float(y), float(z))  # type: ignore[arg-type]
        for event, unit, world, arrival, x, y, z in rows
    ]


def main(arguments: list[str]) -> int:
    if len(arguments) > 1 or arguments[:1] in (["-h"], ["--help"]):
        print(__doc__)
        return 2
    if "WILDSTAR_CLIENT_EXE" not in os.environ:
        print("WILDSTAR_CLIENT_EXE is not set: add it to env.sh (GENESIS_HOME/env.sh), as ./setup-check says")
        return 1
    try:
        creatures = stored_creatures(os.environ, arguments[0] if arguments else terrain_extract.DEFAULT_DATABASE)
        client, assets = dungeon_scan.client_of(os.environ)
        text = listed(client, creatures, assets)
    except (Refused, extract_tables.Corrupt) as refused:
        print("refused: %s" % refused)
        return 1
    LIST.write_text(text)
    print("wrote %d creatures to %s" % (text.count("\n") - 1, LIST))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
