"""Whether the shut doors of a place bar the way, over the floors of the client's files.

    python3.13 -I scripts/data/place_way.py props WORLD PROP [PROP]   prints the model and place of each prop
    python3.13 -I scripts/data/place_way.py way WORLD REQUEST         prints the report's lines for one place

Run as dungeon_scan.py is. `tools/import_place` runs both.

A request is JSON. It holds `door_words`, one of which a door's model has in its file name; `claimed`, the active
prop ids with a door row of their own, which open in the run; `held`, the doors the place claims with no door row,
which stay shut; `starts`, each [name, x, y, z] where a player is put; and `stands`, each
[goal, name, x, y, z, within] a goal needs a player at. A `within` over 0 is for a place that may be
no floor, a panel on a wall or an arrival's circle: a floor that near it in ground and height will do.

The walk is stored_floors.py's (cave_floors.py's module doc), from each start no earlier walk reached, no farther
than MARGIN past the farthest stand. A claimed door is left out; every other prop keeps its idle shape, a door's
shut one, whose top is no floor. A walk has no width, and a prop whose row names another start animation is read in
its idle one. A door bars the way when opening it, alone or with the other
unclaimed doors, reaches a stand that no walk reached with it shut; opening is leaving the prop out. A prop has a line
of its own when it is a door or opening it changes what the walks reach; the other props whose model can change shape
are counted by model.

A start with no floor under it is named and no walk begins there; a door that bars nothing is then "not on the way
walked". The script refuses a file it cannot read and a place where no start has a floor, naming it.
"""

import json
import math
import os
import sys
from collections import Counter, defaultdict
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(REPOSITORY / ".claude" / "skills" / "decoding-the-client" / "scripts"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "setup"))
sys.path.insert(0, str(REPOSITORY / "scripts" / "data"))

import cave_floors  # noqa: E402
import dungeon_scan  # noqa: E402
import extract_tables  # noqa: E402
import stored_floors  # noqa: E402
from decompiled import Refused  # noqa: E402

UNDER = 2.0  # how far over a start's height its floor may lie, the grading's own reach
MARGIN = 100.0  # how far past the farthest stand the walk goes for a way round, a marked guess


def origin(prop: dungeon_scan.Prop) -> tuple[float, float, float]:
    return dungeon_scan.placed([(0.0, 0.0, 0.0)], prop.chain)[0]


def name_of(prop: dungeon_scan.Prop) -> str:
    return prop.model.rsplit("/", 1)[-1]


def prop_lines(client: dungeon_scan.Client, asset: str, wanted: list[int]) -> list[str]:
    """The id, model and place of each prop of `wanted` the world's files hold."""
    return [
        "%d\t%s\t%.2f\t%.2f\t%.2f" % (prop.id, prop.model, *origin(prop))
        for prop in dungeon_scan.world_props(client, asset)
        if prop.id in wanted
    ]


class Walls(stored_floors.Grounded):
    """The floors of `scene`, and walls of two kinds: those no one opens, `fixed`, and those of the props that may be
    opened, each by its prop id in `layers`."""

    def __init__(self, scene: dungeon_scan.Scene, fixed: cave_floors.Cave, layers: dict[int, cave_floors.Cave]):
        super().__init__(scene)
        self.fixed = fixed
        self.layers = defaultdict(list)
        for prop, layer in layers.items():
            for square in layer.squares:
                self.layers[square].append((prop, layer))
        self.opened: frozenset = frozenset()
        self.stopped: set[int] = set()  # the props that stopped a move, for each stopped move at least one of them

    def blocked(self, start, end) -> bool:
        if self.fixed.blocked(start, end):
            return True
        for square in {(cave_floors._square(x), cave_floors._square(z)) for x, _, z in (start, end)}:
            for prop, layer in self.layers.get(square, ()):
                if prop not in self.opened and layer.blocked(start, end):
                    self.stopped.add(prop)
                    return True
        return False


class Flood(cave_floors.Walk):
    """A walk that can be seeded at more places and grown again once a door opens, so that only what the opening
    adds is walked."""

    def __init__(self, cave: Walls, arrival, step: float, far: float):
        self.cave, self.step, self.far = cave, step, far
        self.x, _, self.z = arrival
        self.reached: dict[tuple[int, int], set[float]] = defaultdict(set)
        self.grow([self.seed(arrival)])

    def seed(self, arrival) -> tuple[int, int, float]:
        """The floor under a place a player is put, reached; raises Refused for none."""
        x, height, z = arrival
        i, j = round((x - self.x) / self.step), round((z - self.z) / self.step)
        under = [floor for floor, _ in self.cave.floors(*self._point(i, j, 0.0)[::2]) if floor <= height + UNDER]
        if not under:
            raise Refused("no floor under the start %.2f %.2f %.2f" % arrival)
        self.reached[i, j].add(max(under))
        return i, j, max(under)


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

    def opened(self, boxes: list) -> "Flood":
        """This walk grown again from the floors beside the boxes (low x, high x, low z, high z), with the props the
        cave now counts as open."""
        grown = object.__new__(Flood)
        grown.cave, grown.step, grown.far, grown.x, grown.z = self.cave, self.step, self.far, self.x, self.z
        grown.reached = defaultdict(set, {place: set(floors) for place, floors in self.reached.items()})
        beside = []
        for low_x, high_x, low_z, high_z in boxes:
            for i in range(int((low_x - self.x) / self.step) - 2, int((high_x - self.x) / self.step) + 3):
                for j in range(int((low_z - self.z) / self.step) - 2, int((high_z - self.z) / self.step) + 3):
                    beside += [(i, j, floor) for floor in self.reached.get((i, j), ())]
        grown.grow(beside)
        return grown


class Way:
    """The walks of one place, with chosen props left out."""

    def __init__(self, client: dungeon_scan.Client, asset: str, request: dict):
        self.client, self.asset, self.starts = client, asset, request["starts"]
        self.stands = request["stands"]
        self.claimed = set(request["claimed"])
        self.held = set(request["held"]) - self.claimed
        self.door_words = request["door_words"]

        def near(prop: dungeon_scan.Prop) -> bool:
            x, _, z = origin(prop)
            reach = stored_floors.FAR + dungeon_scan.BUILDINGS_NEAR
            return any(math.hypot(x - start[1], z - start[3]) <= reach for start in self.starts)

        self.props = [prop for prop in dungeon_scan.world_props(client, asset) if near(prop)]

    def walk(self, candidates: list[dungeon_scan.Prop], doors: set[int]):
        """Walks the place with every candidate shut. `doors` are candidates whose tops are no floor."""
        ids = {prop.id for prop in candidates}
        kept = [prop for prop in self.props if prop.id not in self.claimed]
        fixed = cave_floors.Cave(dungeon_scan.Scene(self.client, self.asset, [p for p in kept if p.id not in ids]))
        layers, self.boxes = {}, {}
        for prop in candidates:
            scene = dungeon_scan.Scene(self.client, self.asset, [prop])
            layers[prop.id] = cave_floors.Cave(scene)
            self.boxes[prop.id] = [box for _, _, box in scene.meshes]
        floors = dungeon_scan.Scene(self.client, self.asset, [p for p in kept if p.id not in doors])
        self.cave = Walls(floors, fixed, layers)
        self.floods: list[Flood] = []
        self.floorless: list[str] = []
        refusals = []
        for name, x, y, z in self.starts:
            if any(flood.reaches(x, y, z) for flood in self.floods):
                continue
            try:
                self._walk_from((x, y, z))
            except Refused as refused:
                self.floorless.append(name)
                refusals.append("%s (%s)" % (refused, name))
        if not self.floods:
            raise Refused("; ".join(refusals) or "the place has no start")
        stands = self.stands_of(self.floods)
        self.walked = {frozenset(): (stands, frozenset(self.cave.stopped))}

    def _walk_from(self, start: tuple[float, float, float]):
        """Grows the walk that is near the start, or begins one there; raises Refused for no floor under it."""
        x, _, z = start
        near = [f for f in self.floods if math.hypot(x - f.x, z - f.z) <= f.far]
        if near:
            near[0].grow([near[0].seed(start)])
            return
        # No farther than the farthest stand of this part of the world, and a way round it.
        away = [math.hypot(s[2] - x, s[4] - z) for s in self.stands]
        far = min(stored_floors.FAR, max([a for a in away if a <= stored_floors.FAR], default=0.0) + MARGIN)
        self.floods.append(Flood(self.cave, start, stored_floors.STEP, far))

    def stands_of(self, floods: list[Flood]) -> frozenset:
        return frozenset(
            number
            for number, (_, _, x, y, z, within) in enumerate(self.stands)
            if any(flood.gets_to(x, y, z, within) for flood in floods)
        )

    def reached(self, opened: frozenset) -> frozenset:
        """The numbers of the stands a walk reaches with `opened` left out. Leaving out more props that never stopped
        a walk adds no move to it, so its answer stands for them too."""
        for walked, (stands, stopped) in self.walked.items():
            if walked <= opened and not (opened - walked) & stopped:
                return stands
        self.cave.opened, self.cave.stopped = opened, set()
        boxes = [box for prop in opened for box in self.boxes[prop]]
        stands = self.stands_of([flood.opened(boxes) for flood in self.floods])
        # The walk grows from the shut one, whose other stops still hold.
        self.walked[opened] = stands, (self.walked[frozenset()][1] | self.cave.stopped) - opened
        self.cave.opened = frozenset()
        return stands

    def opening(self, doors: list, changing: list) -> list:
        """The props of `changing` that add to what the walk reaches once the doors are open. Those of one model are
        tried together first, since a place may hold hundreds that change nothing."""
        open_doors = frozenset(prop.id for prop in doors)

        def adds(props: list) -> bool:
            return bool(self.reached(open_doors | {prop.id for prop in props}) - self.reached(open_doors))

        if len(self.reached(frozenset())) == len(self.stands) or not adds(changing):
            return []
        found = []
        for model in sorted({name_of(prop) for prop in changing}):
            of_model = [prop for prop in changing if name_of(prop) == model]
            if adds(of_model):
                found += [prop for prop in of_model if adds([prop])] or of_model
        return found

    def barring(self, candidates: list[dungeon_scan.Prop]) -> dict[int, frozenset]:
        """For each candidate that bars a way, the stands it bars."""
        shut = self.reached(frozenset())
        every = frozenset(prop.id for prop in candidates)
        if len(shut) == len(self.stands) or not self.reached(every) - shut:
            return {}
        found = {}
        for prop in candidates:
            alone = self.reached(frozenset([prop.id])) - shut
            without = self.reached(every) - self.reached(every - {prop.id})
            if alone | without:
                found[prop.id] = alone | without
        return found


def stand_names(stands: list) -> str:
    """The goals and names of the stands, each once with how many there are."""
    counted = Counter("goal %d, %s" % (stand[0], stand[1]) for stand in stands)
    return "; ".join(name if n == 1 else "%s (%d)" % (name, n) for name, n in counted.items())


def lines(client: dungeon_scan.Client, asset: str, request: dict) -> list[str]:
    """The report's `way` and `doors` lines for one place."""
    way = Way(client, asset, request)
    unclaimed = [prop for prop in way.props if prop.id not in way.claimed and not prop.passable]
    shapes = dungeon_scan.shapes_by_model(client, unclaimed)
    solid = [prop for prop in unclaimed if not prop.model.endswith(".m3") or shapes[prop.model]]
    doors = [prop for prop in solid if any(word in name_of(prop).lower() for word in way.door_words)]
    changing = [prop for prop in solid if prop not in doors and len(shapes.get(prop.model, [])) > 1]
    candidates = doors + changing
    way.walk(candidates, {prop.id for prop in doors})
    shut = way.reached(frozenset())
    every = frozenset(prop.id for prop in candidates)
    barring = way.barring(doors + way.opening(doors, changing))
    opened = way.reached(every)
    # What the barring doors do not open together, one of several others must.
    alone = "" if way.reached(frozenset(barring)) == opened else " by itself"
    unreached = []
    every_stand = frozenset(range(len(way.stands)))
    for why, numbers in (("behind a shut prop", opened - shut), ("no way found", every_stand - opened - shut)):
        if numbers:
            unreached.append("%s (%s)" % (stand_names([way.stands[n] for n in sorted(numbers)]), why))
    said = [
        "way      from %s: %d of %d goal stands reached%s%s"
        % (
            ", ".join(start[0] for start in way.starts if start[0] not in way.floorless),
            len(shut),
            len(way.stands),
            "".join("; no walk from %s, which has no floor under it" % name for name in way.floorless),
            "; not reached: " + "; ".join(unreached) if unreached else "",
        ),
        "doors    %d claimed; %d more are shut and solid:"
        % (len(way.claimed | way.held), len([prop for prop in doors if prop.id not in way.held])),
    ]
    listed = sorted(doors + [prop for prop in changing if prop.id in barring], key=lambda prop: prop.id)
    for prop in listed:
        if prop.id in barring:
            verdict = "bars the way to " + stand_names([way.stands[n] for n in sorted(barring[prop.id])])
        else:
            # Where a start has no floor, part of the place may not have been walked.
            verdict = "not on the way walked" if way.floorless else "not on the way" + alone
        if prop.id in way.held:
            verdict = "claimed, with no door row: " + verdict
        said.append("         %d %s (%.1f %.1f %.1f): %s" % (prop.id, name_of(prop), *origin(prop), verdict))
    others = Counter(name_of(prop) for prop in changing if prop.id not in barring)
    if others:
        counts = ", ".join("%s %d" % entry for entry in sorted(others.items()))
        said.append("         other props that can change shape: " + counts)
    return said


def main(arguments: list[str]) -> int:
    if len(arguments) < 3 or arguments[0] not in ("props", "way"):
        print(__doc__)
        return 2
    if "WILDSTAR_CLIENT_EXE" not in os.environ:
        print("WILDSTAR_CLIENT_EXE is not set: add it to env.sh (GENESIS_HOME/env.sh), as ./setup-check says")
        return 1
    try:
        client, assets = dungeon_scan.client_of(os.environ)
        asset = assets[int(arguments[1])]
        if arguments[0] == "props":
            said = prop_lines(client, asset, [int(prop) for prop in arguments[2:]])
        else:
            said = lines(client, asset, json.loads(arguments[2]))
    except (Refused, extract_tables.Corrupt) as refused:
        print("refused: %s" % refused)
        return 1
    print("".join(line + "\n" for line in said), end="")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
