"""The floor under each creature of the hidden caves, from the client's cave models, and whether a walk from the
cave's arrival place reaches it.

    python3.13 -I scripts/data/cave_floors.py DATABASE    writes test/fixture/cave_floors.tsv

Run with ~/.genesis-prime/env.sh read (WILDSTAR_CLIENT_EXE names the client; PGHOST, PGPORT and PGUSER the
Postgres), with the client's game tables extracted (scripts/setup/extract_tables.py), for World.tbl and
WorldLocation2.tbl, and with DATABASE holding every migration of priv/migrations: the creatures' places are read
from it. A ClientData.index of any build but 16042 is refused.

The list: one row per creature of a cave's event: its event, number, x, z, the height of its floor, the name of the
file it stands on, and whether the walk reaches it ('yes' or 'no'). A creature with no floor has 'none' for the
height and the file.

The floors are those `dungeon_scan.py` gives, among the props near the arrival place (`dungeon_scan.props_near`),
less those with an underside within dungeon_scan.HEADROOM above. The ground is not read: a cave lies under it. A
model's top (.m3) is a creature's floor only up to PROP_TOP above a surface of a room (.i3) at that place. A creature's
floor is, of those at its x and z that the walk reaches, the one nearest its stored height, and with none reached the
nearest of all.

The walk goes from the highest floor under the arrival place, no farther than FAR, by moves of one STEP east,
south or both. It takes a neighbour's floor when that is no more than JUMP higher or lower and no triangle crosses
the line between the two at CHEST above them. It is a line and has no width, so it passes a gap too narrow for a
body. STEP, FAR, CHEST and PROP_TOP are marked guesses, and so is JUMP as the deepest drop.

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
STEP = 0.75  # the length of one move of the walk east or south; at 1.5 it misses narrow ways
JUMP = 2.5  # UnitProperty2 row 129 (JumpHeight), its defaultValue; that it counts world units is a guess
FAR = 230.0  # how far from the arrival place the walk goes
CHEST = 1.5  # the height over two floors at which the way between them is tried
PROP_TOP = 3.0  # how far over a room's surface a model's top is still a floor
BIN = 4.0  # the side of the squares the triangles are sorted into
UNDER = 2.0  # how far over a start's height its floor may lie, the grading's own reach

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
    # Written out: a walk asks this more than anything else.
    (ax, ay, az), (bx, by, bz) = one
    (cx, cy, cz), (dx, dy, dz) = other
    return ax <= dx and cx <= bx and az <= dz and cz <= bz and ay <= dy and cy <= by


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

    def __init__(self, scene: dungeon_scan.Scene):
        self.squares: dict[tuple[int, int], list[tuple[str, list[Point], Box]]] = defaultdict(list)
        for model, (vertices, indices), _ in scene.meshes:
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
                if not any(
                    height + dungeon_scan.SHEET <= under < height + dungeon_scan.HEADROOM for under in undersides
                )
            ]
        return self.known[x, z]

    def blocked(self, start: Point, end: Point) -> bool:
        """Whether a triangle crosses the line."""
        low, high = line = _box((start, end))
        return any(
            _overlap(line, box) and _crosses(start, end, corners)
            for i in range(_square(low[0]), _square(high[0]) + 1)
            for j in range(_square(low[2]), _square(high[2]) + 1)
            for _, corners, box in self.squares.get((i, j), [])
        )


class Walk:
    """Where a walk from the arrival place gets: the floors it reaches at each point of its grid."""

    def __init__(self, cave: Cave, arrival: Point, step: float = STEP, far: float = FAR, under: float = 0.0):
        """Walks from the floor under the arrival place, one up to `under` over it among them; raises Refused for
        none."""
        self.cave, self.step, self.far = cave, step, far
        self.x, _, self.z = arrival
        self.reached: dict[tuple[int, int], set[float]] = defaultdict(set)
        self.grow([self.seed(arrival, under)])

    def grow(self, todo: list[tuple[int, int, float]]):
        """Walks on from the reached floors of `todo` until there is no more."""
        while todo:
            i, j, floor = todo.pop()
            here = self._point(i, j, floor)
            for place in self._around(i, j):
                for other, _ in self.cave.floors(*self._point(*place, 0.0)[::2]):
                    if other not in self.reached.get(place, ()) and self._passes(here, self._point(*place, other)):
                        self.reached[place].add(other)
                        todo.append((*place, other))

    def seed(self, arrival: Point, under: float = UNDER) -> tuple[int, int, float]:
        """The floor under a place a player is put, reached; raises Refused for none."""
        x, height, z = arrival
        i, j = round((x - self.x) / self.step), round((z - self.z) / self.step)
        floors = [floor for floor, _ in self.cave.floors(*self._point(i, j, 0.0)[::2]) if floor <= height + under]
        if not floors:
            raise Refused("no floor under the start %.2f %.2f %.2f" % arrival)
        self.reached[i, j].add(max(floors))
        return i, j, max(floors)

    def gets_to(self, x: float, y: float, z: float, within: float) -> bool:
        """Whether the walk gets to the place, or for a place with a `within`, to a floor that near it."""
        if self.reaches(x, y, z):
            return True
        if not within:
            return False
        low_i, high_i = (math.floor((x + side - self.x) / self.step) for side in (-within, within))
        low_j, high_j = (math.floor((z + side - self.z) / self.step) for side in (-within, within))
        return any(
            math.hypot(self.x + i * self.step - x, self.z + j * self.step - z) <= within and abs(floor - y) <= within
            for i in range(low_i, high_i + 2)
            for j in range(low_j, high_j + 2)
            for floor in self.reached.get((i, j), ())
        )

    def _point(self, i: int, j: int, floor: float) -> Point:
        return self.x + i * self.step, floor, self.z + j * self.step

    def _around(self, i: int, j: int) -> list[tuple[int, int]]:
        """The grid's places at (i, j) and one move from it, no farther than `far` from the arrival place."""
        places = itertools.product(range(i - 1, i + 2), range(j - 1, j + 2))
        return [place for place in places if math.hypot(*place) * self.step <= self.far]

    def _passes(self, here: Point, there: Point) -> bool:
        """Whether a body gets from one floor to the other in one move."""
        chests = [(x, floor + CHEST, z) for x, floor, z in (here, there)]
        return abs(there[1] - here[1]) <= JUMP and not self.cave.blocked(*chests)

    def reaches(self, x: float, y: float, z: float) -> bool:
        """Whether one move from a reached floor gets to the floor at (x, y, z)."""
        nearest = round((x - self.x) / self.step), round((z - self.z) / self.step)
        return any(
            self._passes(self._point(*place, floor), (x, y, z))
            for place in self._around(*nearest)
            for floor in self.reached.get(place, ())
        )


def floor_of(
    cave: Cave, walk: Walk, x: float, y: float, z: float, over_rooms: bool = True
) -> tuple[float, str, bool] | None:
    """The floor of a creature at (x, y, z) (the module doc) as height, file and whether the walk reaches it.
    `over_rooms` takes a model's top only when it lies up to PROP_TOP above a room's surface."""
    rooms = [surface.height for surface in cave.surfaces(x, z) if surface.up and surface.model.endswith(".i3")]
    found = [
        (not walk.reaches(x, height, z), abs(height - y), height, model)
        for height, model in cave.floors(x, z)
        if not (over_rooms and model.endswith(".m3")) or any(0 <= height - room <= PROP_TOP for room in rooms)
    ]
    if not found:
        return None
    unreached, _, height, model = min(found)
    return height, model, not unreached


def floor_columns(found: tuple[float, str, bool] | None) -> tuple[str, str, str]:
    """A floor's height, file and reach as the list writes them."""
    if not found:
        return "none", "none", "no"
    height, model, reached = found
    return "%.2f" % height, model.rsplit("/", 1)[-1], "yes" if reached else "no"


def listed(client: dungeon_scan.Client, creatures: list[Creature], assets: dict[int, str]) -> str:
    """The list's text for the creatures, by event and number."""
    rows = []
    for event, of_event in itertools.groupby(sorted(creatures), key=lambda creature: creature.event):
        units = list(of_event)
        asset, arrival = assets[units[0].world], units[0].arrival
        cave = Cave(dungeon_scan.Scene(client, asset, dungeon_scan.props_near(client, asset, arrival)))
        walk = Walk(cave, arrival)
        for creature in units:
            floor = floor_columns(floor_of(cave, walk, creature.x, creature.y, creature.z))
            rows.append("%d\t%d\t%.4f\t%.4f\t%s\t%s\t%s\n" % (event, creature.unit, creature.x, creature.z, *floor))
    return HEADER + "".join(rows)


def arrival_places(env, wanted: set[int]) -> dict[int, Point]:
    """The places of the WorldLocation2 rows `wanted`; raises Refused for a row the table lacks."""
    table = terrain_extract.table_bytes(env, "WorldLocation2")
    columns = {"ID": 3, "position0": 4, "position1": 4, "position2": 4}
    places = {
        row["ID"]: (row["position0"], row["position1"], row["position2"])
        for row in terrain_extract.table_rows(table, "WorldLocation2.tbl", columns)
        if row["ID"] in wanted
    }
    absent = sorted(wanted - set(places))
    if absent:
        raise Refused("WorldLocation2.tbl has no row %s" % absent)
    return places  # type: ignore[return-value]


def stored_creatures(env, database: str) -> list[Creature]:
    """The caves' creatures as the database places them, each with its cave's arrival place (WorldLocation2)."""
    rows = terrain_extract.query_rows(database, ARRIVALS, "the caves' creatures")
    arrivals = arrival_places(env, {int(row[3]) for row in rows})
    return [
        Creature(int(event), int(unit), int(world), arrivals[int(arrival)], float(x), float(y), float(z))  # type: ignore[arg-type]
        for event, unit, world, arrival, x, y, z in rows
    ]


def command(arguments: list[str], usage: str | None, text_of, to: Path) -> int:
    """Writes to `to` the list `text_of` makes from the one argument, a database's name, and the client's files."""
    if len(arguments) != 1 or arguments[0] in ("-h", "--help"):
        print(usage)
        return 2
    if "WILDSTAR_CLIENT_EXE" not in os.environ:
        print("WILDSTAR_CLIENT_EXE is not set: add it to env.sh (GENESIS_HOME/env.sh), as ./setup-check says")
        return 1
    try:
        text = text_of(arguments[0])
    except (Refused, extract_tables.Corrupt) as refused:
        print("refused: %s" % refused)
        return 1
    to.write_text(text)
    print("wrote %d creatures to %s" % (text.count("\n") - 1, to))
    return 0


def made(database: str) -> str:
    creatures = stored_creatures(os.environ, database)
    client, assets = dungeon_scan.client_of(os.environ)
    return listed(client, creatures, assets)


def main(arguments: list[str]) -> int:
    return command(arguments, __doc__, made, LIST)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
