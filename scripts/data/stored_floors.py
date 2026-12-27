"""The floor under each stored creature, use object and exit of a walked world, from the client's files, and whether a walk from the
world's arrival place reaches it.

    python3.13 -I scripts/data/stored_floors.py DATABASE    writes test/fixture/stored_floors.tsv

Run as cave_floors.py is, with DATABASE holding every migration of priv/migrations: the creatures' places are read
from content.spawn, for the worlds of ARRIVALS.

The list: one row per stored unit but a door (a creature below is any of them): its world, its spawn's id, x, z, the ground's height at its place ('none'
where the files give none), the height of its floor, the name of the file it stands on ('ground' for the area
files), and whether the walk reaches it ('yes' or 'no'). A creature with no floor has 'none' for the height and the
file.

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

LIST = REPOSITORY / "test" / "fixture" / "stored_floors.tsv"
HEADER = "world\tspawn\tx\tz\tground\tfloor\tmodel\treached\n"
ARRIVALS = {3180: 48725}  # each walked world's arrival place, a WorldLocation2 row
IRIS_DOORWAY = "prp_door_iriseldanmicro_"  # the airlocks' door and its frame (`World.3180.iris_doors`)
STEP = 1.0
FAR = 750.0  # Fragment Zero's farthest creature lies some 740 from its arrival place
# Entity type 4 is a door, whose place is its prop's.
SPAWNS = "select world_id, id, x, y, z from content.spawn where entity_type <> 4 and world_id in (%s) order by 1, 2"


class Stored(NamedTuple):
    """One stored creature: its spawn's id and its place."""

    spawn: int
    x: float
    y: float
    z: float


class Grounded(cave_floors.Cave):
    """A world's triangles and its ground."""

    def __init__(self, scene: dungeon_scan.Scene):
        super().__init__(scene)
        self.ground_at = scene.ground_at

    def surfaces(self, x: float, z: float) -> list[dungeon_scan.Surface]:
        ground = self.ground_at(x, z)
        found = super().surfaces(x, z)
        return found if ground is None else [*found, dungeon_scan.Surface(ground, True, True, "ground")]


def listed(client: dungeon_scan.Client, world: int, asset: str, arrival: tuple, creatures: list[Stored]) -> str:
    """The list's rows for one world's creatures."""
    def walked(prop: dungeon_scan.Prop) -> bool:
        x, _, z = dungeon_scan.placed([(0.0, 0.0, 0.0)], prop.chain)[0]
        near = math.hypot(x - arrival[0], z - arrival[2]) <= FAR + dungeon_scan.BUILDINGS_NEAR
        return near and not prop.model.rsplit("/", 1)[-1].startswith(IRIS_DOORWAY)

    props = [prop for prop in dungeon_scan.world_props(client, asset) if walked(prop)]
    cave = Grounded(dungeon_scan.Scene(client, asset, props))
    walk = cave_floors.Walk(cave, arrival, STEP, FAR)
    rows = []
    for creature in creatures:
        ground = cave.ground_at(creature.x, creature.z)
        found = cave_floors.floor_of(cave, walk, creature.x, creature.y, creature.z, over_rooms=False)
        rows.append(
            "%d\t%d\t%.4f\t%.4f\t%s\t%s\t%s\t%s\n"
            % (world, creature.spawn, creature.x, creature.z, "none" if ground is None else "%.2f" % ground,
               *cave_floors.floor_columns(found))
        )
    return "".join(rows)


def made(database: str) -> str:
    query = SPAWNS % ", ".join(map(str, sorted(ARRIVALS)))
    spawns = terrain_extract.query_rows(database, query, "the walked worlds' creatures")
    arrivals = cave_floors.arrival_places(os.environ, set(ARRIVALS.values()))
    client, assets = dungeon_scan.client_of(os.environ)
    parts = [HEADER]
    for world, row in sorted(ARRIVALS.items()):
        creatures = [
            Stored(int(spawn), float(x), float(y), float(z)) for of, spawn, x, y, z in spawns if int(of) == world
        ]
        parts.append(listed(client, world, assets[world], arrivals[row], creatures))
    return "".join(parts)


if __name__ == "__main__":
    sys.exit(cave_floors.command(sys.argv[1:], __doc__, made, LIST))
