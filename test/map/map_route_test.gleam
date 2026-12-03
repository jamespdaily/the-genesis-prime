//// The map's sight of the creatures that walk a route (`genesis_prime/map/map`, `genesis_prime/shared/unit/sight`
//// `sees_within`, `genesis_prime/shared/creature/spawn_cell`), run as the pure rule it is. Expected values come
//// from these places.
//// - Sight: 1024 units, in three dimensions, inclusive (the decision on issue 272, `unit.range`).
//// - The Design (section 7, D1): a player sees a creature that walks a route whenever it is within sight of the
////   sphere that holds the route, with no tracking of where in it the creature is; the spawn sits in every cell
////   the sphere touches, and each spawn is found once however many cells it is in; no ring holds it in this step.
//// - The numbers of the rows below are the Design's: the sphere's centre C = (0, 0, 0), R = 200, the spawn point
////   S = (150, 0, 0) on the route, so a player 1,200 from C is 1,350 from S: a point spawn at S would not be seen.

import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message.{Join, Moved} as map_message
import genesis_prime/platform/address/generation.{type Generation}
import genesis_prime/platform/step/step.{
  type QuietServiceStep, Asked, CallerId, ConnectionId, OwnEvent, Started, Told,
  WatchId,
}
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/spawn_cell
import genesis_prime/shared/unit/unit_news
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import map/map_support
import shared/creature/spawn_support
import support/join_support
import support/map_spawn_support as spawns
import support/place_support
import tools/owned_test

const started_at_ms = 5000

/// A place in the test map's world.
fn at(x x: Float, y y: Float, z z: Float) -> Place {
  place_support.at(world_id: 3460, world_zone_id: 6009, x:, y:, z:)
}

/// A map whose spawn 1 stands at S = (150, 0, 0), found through the route's sphere of centre (0, 0, 0) and radius
/// 200 when `routed`, as a point spawn when not; started.
fn started(routed routed: Bool) -> State {
  started_of(spawn: spawn_support.battle_beast(number: 1, x: 150.0), routed:)
}

fn started_of(spawn spawn: creature_spawn.Spawn, routed routed: Bool) -> State {
  let spawns = [spawn]
  let world = spawn.world_spawns(spawns:, objects: [])
  let world = case routed {
    True ->
      spawn.with_routes(
        world:,
        bounds: dict.from_list([
          #(
            SpawnId(1),
            spawn.RouteBound(centre: at(x: 0.0, y: 0.0, z: 0.0), radius: 200.0),
          ),
        ]),
      )
    False -> world
  }
  let state = map_support.with_world(incarnation: 1, world:)
  let #(state, _) =
    spawns.feed(state:, at_ms: started_at_ms, event: OwnEvent(Started))
  state
}

fn join(
  state state: State,
  connection connection: Int,
  place place: Place,
  elapsed_ms elapsed_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  spawns.step_with_start(
    state:,
    at_ms: started_at_ms + elapsed_ms,
    event: OwnEvent(Asked(
      caller: CallerId(connection),
      message: Join(
        joiner: ConnectionId(connection),
        character: map_support.character(100 + connection),
        place:,
        alive: True,
        hidden: set.new(),
        start: join_support.start(),
        ordinal: 1,
        stamp: step.Now(monotonic_ms: 0, filetime: 0),
        writer: None,
      ),
    )),
  )
}

fn move(
  state state: State,
  connection connection: Int,
  place place: Place,
  elapsed_ms elapsed_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  spawns.feed(
    state:,
    at_ms: started_at_ms + elapsed_ms,
    event: OwnEvent(
      Told(message: Moved(
        unit: map_support.unit(state:, connection:),
        place:,
        seq: elapsed_ms,
      )),
    ),
  )
}

/// Whether a player that joins at `place` sees the spawn: its creature starts for that player.
fn sees(routed routed: Bool, place place: Place) -> Bool {
  let #(_, taken) =
    join(state: started(routed:), connection: 1, place:, elapsed_ms: 1000)
  spawns.starts(taken) != []
}

pub fn a_routed_spawn_is_in_sight_by_its_sphere_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      // #(row, place, sees by its sphere, sees as a point spawn at S)
      #(
        "1,200 from C (1,350 from S)",
        at(x: -1200.0, y: 0.0, z: 0.0),
        True,
        False,
      ),
      #(
        "exactly 1,224 from C (1,074 from S): inclusive",
        at(x: 1224.0, y: 0.0, z: 0.0),
        True,
        False,
      ),
      #("1,224.01 from C", at(x: 1224.01, y: 0.0, z: 0.0), False, False),
      #(
        "1,224 above C: height counts",
        at(x: 0.0, y: 1224.0, z: 0.0),
        True,
        False,
      ),
      #("1,224.01 above C", at(x: 0.0, y: 1224.01, z: 0.0), False, False),
      #("1,224 along z", at(x: 0.0, y: 0.0, z: 1224.0), True, False),
      #(
        "800 from C and 950 from S: seen either way",
        at(x: -800.0, y: 0.0, z: 0.0),
        True,
        True,
      ),
    ],
    fn(row) {
      let #(name, place, by_sphere, as_point) = row
      assert sees(routed: True, place:) == by_sphere
        as { name <> ": by the route's sphere" }
      assert sees(routed: False, place:) == as_point
        as { name <> ": as a point spawn at S" }
    },
  )
}

pub fn a_spawn_in_four_cells_is_found_once_and_seen_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // A circle of radius 100 around the corner of four cells (256, 256) touches all four, so the index holds the
  // spawn four times and `near` still lists it once.
  let cells = spawn_cell.index_spread([#(SpawnId(1), 256.0, 256.0, 100.0)])
  assert spawn_cell.entries(cells:) == 4
    as "the index holds it in each cell its circle touches"
  assert spawn_cell.near(cells:, x: 256.0, z: 256.0, range: 500.0)
    == [SpawnId(1)]
    as "a scan that reaches all four cells lists it once"
  // The map starts its creature once for a player who sees it.
  let #(state, taken) =
    join(
      state: started(routed: True),
      connection: 1,
      place: at(x: 150.0, y: 0.0, z: 0.0),
      elapsed_ms: 1000,
    )
  assert list.length(spawns.starts(taken)) == 1
    as "one creature starts for the player who sees the spawn"
  assert spawns.creature_sends(taken) == []
    as "and no Seen follows the start's own first viewer"
  // Out of sight: one Unseen of the held generation; into sight again: the creature, live, is told Seen once.
  let #(state, left) =
    move(
      state:,
      connection: 1,
      place: at(x: 3000.0, y: 0.0, z: 0.0),
      elapsed_ms: 2000,
    )
  let creature = spawns.creature_of(state:, spawn: 1)
  assert spawns.creature_sends(left) == [#(creature.0, "Unseen by 1")]
    as "moving out of the sphere's sight sends Unseen once"
  let #(state, back) =
    move(
      state:,
      connection: 1,
      place: at(x: -1200.0, y: 0.0, z: 0.0),
      elapsed_ms: 3000,
    )
  assert spawns.creature_sends(back) == [#(creature.0, "Seen by 1")]
    as "moving far to near sends Seen once"
  // A stationary player's relation does not change with time: a move of another player does not touch it.
  let held = spawns.generation_of(state:, spawn: 1, connection: 1)
  let #(state, _) =
    join(
      state:,
      connection: 2,
      place: at(x: 9000.0, y: 0.0, z: 0.0),
      elapsed_ms: 4000,
    )
  assert spawns.generation_of(state:, spawn: 1, connection: 1) == held
    as "the first player's relation is the same under the time that passed"
  // Two players that see the spawn each hold a relation.
  let #(state, _) =
    move(
      state:,
      connection: 2,
      place: at(x: 1200.0, y: 0.0, z: 0.0),
      elapsed_ms: 5000,
    )
  assert spawns.relation_of(state:, spawn: 1, connection: 1) != None
    && spawns.relation_of(state:, spawn: 1, connection: 2) != None
    as "two players that see a routed spawn each hold a relation"
}

pub fn a_routed_spawn_is_left_out_of_every_aggro_ring_test() -> Nil {
  use <- owned_test.run(60_000)
  // A hostile spawn at S and a player 2 units from it who has sent ready: a point spawn's ring holds the player
  // (the creature is told `Approached`), a routed one's holds nobody.
  let approached = fn(routed) {
    let state =
      started_of(spawn: spawn_support.dagun(number: 1, x: 150.0), routed:)
    let #(state, _) =
      join(
        state:,
        connection: 1,
        place: at(x: 152.0, y: 0.0, z: 0.0),
        elapsed_ms: 1000,
      )
    let #(_, ready) =
      spawns.ready(state:, at_ms: started_at_ms + 1010, connection: 1)
    list.map(spawns.ring_sends(ready), fn(sent) { sent.1 })
  }
  assert approached(False) == ["Approached by 1"]
    as "a point spawn's ring holds the player beside it"
  assert approached(True) == [] as "a routed spawn is in no ring"
}

/// The snapshot of the creature `unit_id` of this `life` for the player of connection 1, under `generation`.
fn snapshot(
  unit_id unit_id: Int,
  life life: Int,
  generation generation: Generation,
) -> map_message.Message {
  map_message.Snapshot(
    unit_id:,
    life:,
    by: map_support.address(number: 1),
    generation:,
    burst: [
      unit_news.PeerNews(
        unit_id:,
        news: unit_news.Health(health: 52, dead: False),
      ),
    ],
  )
}

/// How many deliveries the map relays when the creature tells it this, at this time after the start.
fn relays(
  state state: State,
  message message: map_message.Message,
  elapsed_ms elapsed_ms: Int,
) -> #(State, Int) {
  let #(state, taken) =
    spawns.feed(
      state:,
      at_ms: started_at_ms + elapsed_ms,
      event: OwnEvent(Told(message:)),
    )
  #(state, spawns.relays_sent(taken))
}

pub fn routed_and_point_spawns_reconcile_through_one_path_test() -> Nil {
  use <- owned_test.run(60_000)
  // The same rows for a routed spawn (back in sight 1,200 from its sphere's centre) and a point spawn (800 away).
  list.each([#(True, -1200.0), #(False, -800.0)], fn(row) {
    reconcile(routed: row.0, back_x: row.1)
  })
}

fn reconcile(routed routed: Bool, back_x back_x: Float) -> Nil {
  // The existing family of rules (`map_relay_test`, `map_respawn_test`) on a routed spawn: the viewer's relation
  // holds the generation of its sight and the creature's life, and a snapshot of another is dropped.
  let #(state, _) =
    join(
      state: started(routed:),
      connection: 1,
      place: at(x: 150.0, y: 0.0, z: 0.0),
      elapsed_ms: 1000,
    )
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  let first = spawns.generation_of(state:, spawn: 1, connection: 1)
  // Leave the sphere's sight and come back before the first snapshot arrived.
  let #(state, _) =
    move(
      state:,
      connection: 1,
      place: at(x: 3000.0, y: 0.0, z: 0.0),
      elapsed_ms: 2000,
    )
  let #(state, _) =
    move(
      state:,
      connection: 1,
      place: at(x: back_x, y: 0.0, z: 0.0),
      elapsed_ms: 3000,
    )
  let second = spawns.generation_of(state:, spawn: 1, connection: 1)
  assert first != second
    as "the sight that came back holds a generation of its own"
  let #(state, relayed) =
    relays(
      state:,
      message: snapshot(unit_id:, life:, generation: first),
      elapsed_ms: 3100,
    )
  assert relayed == 0 as "the snapshot of the sight that ended is dropped"
  let #(state, relayed) =
    relays(
      state:,
      message: snapshot(unit_id:, life: life + 1, generation: second),
      elapsed_ms: 3200,
    )
  assert relayed == 0 as "a snapshot of another life is dropped"
  assert spawns.relation_of(state:, spawn: 1, connection: 1)
    == Some(map.Relation(generation: second, state: map.AwaitingSnapshot))
    as "the relation still awaits the snapshot of its own generation and life"
  // The creature dies and its spawn starts the next life under a new generation: the old life's snapshot is dropped.
  let #(state, _) =
    spawns.expired(state:, at_ms: started_at_ms + 4000, unit_id:, life:)
  let #(state, ended) =
    spawns.creature_ended(
      state:,
      at_ms: started_at_ms + 4100,
      watch: WatchId(life),
    )
  assert list.length(spawns.starts(ended)) == 1
    as "the next life starts for the viewer who still sees the route"
  let third = spawns.generation_of(state:, spawn: 1, connection: 1)
  let #(state, relayed) =
    relays(
      state:,
      message: snapshot(unit_id:, life:, generation: second),
      elapsed_ms: 4200,
    )
  assert relayed == 0 && third != second
    as "the snapshot of the life that ended is dropped under its old generation"
  assert spawns.relation_of(state:, spawn: 1, connection: 1)
    == Some(map.Relation(generation: third, state: map.AwaitingSnapshot))
    as "and the relation awaits the next life's snapshot"
  let #(next_unit, next_life) = spawns.creature_of(state:, spawn: 1)
  let #(_, relayed) =
    relays(
      state:,
      message: snapshot(unit_id: next_unit, life: next_life, generation: third),
      elapsed_ms: 4300,
    )
  assert relayed == 1 as "the next life's own snapshot is relayed"
}
