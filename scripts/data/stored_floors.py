"""The floor under each stored creature, use object and exit of Fragment Zero, and each unit of the optional goals of the
four dungeons of GOAL_UNITS, from the client's files, and whether a walk from the world's arrival place reaches it.

    python3.13 -I scripts/data/stored_floors.py DATABASE    writes test/fixture/stored_floors.tsv

Run as cave_floors.py is, with DATABASE holding every migration of priv/migrations: the creatures' places are read
and the arrival places from content.dungeon, for Fragment Zero and the worlds of GOAL_UNITS.

The list: one row per listed unit, none a door (a creature below is any of them): its world, its spawn's id, x, z, the ground's height at its place ('none'
where the files give none), the height of its floor, the name of the file it stands on ('ground' for the area
files), and whether the walk reaches it ('yes' or 'no'). A creature with no floor has 'none' for the height and the
file.

In a dungeon the walk also starts at the places its pads carry a player to, and then at each stored creature of no
kind of GOAL_UNITS that it has not reached, since Kel Voreth's way in is shut to it; the doors stored for the world
are open. A unit's floor is, of those dungeon_scan.py gives at its place, the one nearest its stored height: the
walk's reading would leave out a floor under the unit's own prop. It is reached when the walk gets as near as the
unit's use reaches (Creature2.activateSpellMaxRange), or within BLOW of a creature that is fought. FAR there is PAST beyond the farthest stored unit of the world.

The floors and the walk are cave_floors.py's (its module doc), with these differences. The ground is a floor: the
world lies both on it and under it. The walk goes through the airlocks, whose doors open in the run: the props of
IRIS_DOORWAY are left out, the door and its frame, whose faces are drawn from both sides, so that the floor rules
read no floor on its threshold. A model's top is a floor wherever it lies, a room below it or none. The walk's
moves are STEP long and it goes no farther than FAR; both are marked guesses. The props are those within FAR and
dungeon_scan.BUILDINGS_NEAR of the arrival place on the ground: a world's files hold parts far from its run.
"""

import math
import os
import sys
from pathlib import Path
from typing import NamedTuple

REPOSITORY = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(REPOSITORY / ".claude" / "skills" / "decoding-the-client" / "scripts"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "setup"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "data"))

import cave_floors  # noqa: E402
import dungeon_scan  # noqa: E402
import terrain_extract  # noqa: E402
from decompiled import Refused  # noqa: E402

LIST = REPOSITORY / "test" / "fixture" / "stored_floors.tsv"
HEADER = "world\tspawn\tx\tz\tground\tfloor\tmodel\treached\n"
FRAGMENT_ZERO = 3180
# The dungeons whose optional goals' units are listed, with the Creature2 rows of those units.
GOAL_UNITS = {
    382: (17191, 24307, 24314, 34697, 36758, 36796, 36862),
    1263: (24675, 24679, 24680, 25230),
    1271: (28774, 29198, 29222, 29254, 29266, 29303, 43171, 43173),
    1336: (32621, 33155, 33302, 33334),
}
BLOW = 4.0  # how near a walk must get to a creature for a player to strike it, a marked guess
PAST = 150.0  # how far past a dungeon's farthest unit its walk goes for a way round, a marked guess
IRIS_DOORWAY = "prp_door_iriseldanmicro_"  # the airlocks' door and its frame (`World.3180.iris_doors`)
STEP = 1.0
FAR = 750.0  # Fragment Zero's farthest creature lies some 740 from its arrival place
SPAWNS = (
    "select world_id, id, x, y, z, creature_id, entity_type, active_prop_id from content.spawn where world_id in (%s)"
    " order by 1, 2"
)
# Each world's start, then the places its pads carry a player to, WorldLocation2 rows.
STARTS = (
    "select world_id, 0, start_location_id from content.dungeon where world_id in (%(worlds)s)"
    " union select world_id, 1, landing_location_id from content.dungeon_pad where world_id in (%(worlds)s)"
    " order by 1, 2, 3"
)


class Stored(NamedTuple):
    """One stored creature: its spawn's id, its place and how near a player must get to use or strike it."""

    spawn: int
    x: float
    y: float
    z: float
    within: float = BLOW


class Dungeon(NamedTuple):
    """What a dungeon's walk has beyond Fragment Zero's: the places pads carry a player to, the props its stored doors
    claim, and the stored creatures it starts at when it has not reached them."""

    landings: list[cave_floors.Point]
    doors: set[int]
    creatures: list[Stored]


class Grounded(cave_floors.Cave):
    """A world's triangles and its ground."""

    def __init__(self, scene: dungeon_scan.Scene):
        super().__init__(scene)
        self.ground_at = scene.ground_at

    def surfaces(self, x: float, z: float) -> list[dungeon_scan.Surface]:
        ground = self.ground_at(x, z)
        found = super().surfaces(x, z)
        return found if ground is None else [*found, dungeon_scan.Surface(ground, True, True, "ground")]


def walk_of(
    client: dungeon_scan.Client, asset: str, arrival: cave_floors.Point, units: list[Stored], dungeon: Dungeon | None
) -> tuple[dungeon_scan.Scene, Grounded, cave_floors.Walk]:
    """The world's files, its floors and its walk, which a dungeon grows from its further starts."""
    far, doors = FAR, set()
    if dungeon:
        placed = units + dungeon.creatures
        far = max(math.hypot(unit.x - arrival[0], unit.z - arrival[2]) for unit in placed) + PAST
        doors = dungeon.doors

    def walked(prop: dungeon_scan.Prop) -> bool:
        x, _, z = dungeon_scan.placed([(0.0, 0.0, 0.0)], prop.chain)[0]
        near = math.hypot(x - arrival[0], z - arrival[2]) <= far + dungeon_scan.BUILDINGS_NEAR
        return near and not prop.model.rsplit("/", 1)[-1].startswith(IRIS_DOORWAY) and prop.id not in doors

    props = [prop for prop in dungeon_scan.world_props(client, asset) if walked(prop)]
    scene = dungeon_scan.Scene(client, asset, props)
    cave = Grounded(scene)
    walk = cave_floors.Walk(cave, arrival, STEP, far, cave_floors.UNDER if dungeon else 0.0)
    if dungeon:
        for landing in dungeon.landings:
            walk.grow([walk.seed(landing)])
        for creature in dungeon.creatures:
            if walk.reaches(creature.x, creature.y, creature.z):
                continue
            try:
                walk.grow([walk.seed((creature.x, creature.y, creature.z))])
            except Refused:
                pass  # a creature stored with no floor of the client under it starts no walk
    return scene, cave, walk


def listed(
    client: dungeon_scan.Client,
    world: int,
    asset: str,
    arrival: tuple,
    units: list[Stored],
    dungeon: Dungeon | None = None,
) -> str:
    """The list's rows for one world's units."""
    scene, cave, walk = walk_of(client, asset, arrival, units, dungeon)
    rows = []
    for unit in units:
        ground = cave.ground_at(unit.x, unit.z)
        if dungeon:
            floors = scene.floors(unit.x, unit.z)
            height, model = min(floors, key=lambda floor: abs(floor[0] - unit.y), default=(None, None))
            found = None if height is None else (height, model, walk.gets_to(unit.x, height, unit.z, unit.within))
        else:
            found = cave_floors.floor_of(cave, walk, unit.x, unit.y, unit.z, over_rooms=False)
        rows.append(
            "%d\t%d\t%.4f\t%.4f\t%s\t%s\t%s\t%s\n"
            % (world, unit.spawn, unit.x, unit.z, "none" if ground is None else "%.2f" % ground,
               *cave_floors.floor_columns(found))
        )
    return "".join(rows)


def uses(env) -> dict[int, float]:
    """How near a player must get to use each creature of GOAL_UNITS that is used, by its Creature2 row."""
    table = terrain_extract.table_bytes(env, "Creature2")
    columns = {"ID": 3, "activateSpellMaxRange": 4}
    wanted = {creature for creatures in GOAL_UNITS.values() for creature in creatures}
    return {
        row["ID"]: row["activateSpellMaxRange"]
        for row in terrain_extract.table_rows(table, "Creature2.tbl", columns)
        if row["ID"] in wanted and row["activateSpellMaxRange"] > 0
    }  # type: ignore[return-value]


def made(database: str) -> str:
    worlds = ", ".join(map(str, sorted([FRAGMENT_ZERO, *GOAL_UNITS])))
    spawns = terrain_extract.query_rows(database, SPAWNS % worlds, "the walked worlds' units")
    starts = terrain_extract.query_rows(database, STARTS % {"worlds": worlds}, "the walked worlds' starts")
    places = cave_floors.arrival_places(os.environ, {int(row) for _, _, row in starts})
    client, assets = dungeon_scan.client_of(os.environ)
    within = uses(os.environ)
    parts = [HEADER]
    for world in sorted([FRAGMENT_ZERO, *GOAL_UNITS]):
        arrival, *landings = [places[int(row)] for of, _, row in starts if int(of) == world]
        rows = [row for row in spawns if int(row[0]) == world]
        # Entity type 4 is a door, whose place is its prop's.
        stored = [
            (int(creature), int(kind), Stored(int(spawn), float(x), float(y), float(z), within.get(int(creature), BLOW)))
            for _, spawn, x, y, z, creature, kind, _ in rows
            if int(kind) != 4
        ]
        dungeon = None
        if world in GOAL_UNITS:
            dungeon = Dungeon(
                landings,
                {int(row[7]) for row in rows if int(row[6]) == 4},
                # Entity type 0 is a creature.
                [unit for creature, kind, unit in stored if kind == 0 and creature not in GOAL_UNITS[world]],
            )
        units = [unit for creature, _, unit in stored if not dungeon or creature in GOAL_UNITS[world]]
        parts.append(listed(client, world, assets[world], arrival, units, dungeon))
    return "".join(parts)


if __name__ == "__main__":
    sys.exit(cave_floors.command(sys.argv[1:], __doc__, made, LIST))
