//// The map's sight of the creatures that walk a route (`genesis_prime/map/map`, `genesis_prime/shared/unit/sight`
//// `sees_within`, `genesis_prime/shared/creature/spawn_cell`), run as the pure rule it is. Expected values come
//// from these places.
//// - Sight: 1024 units, in three dimensions, inclusive (the decision on issue 272, `unit.range`).
//// - The Design (section 7, D1): a player sees a creature that walks a route whenever it is within sight of the
////   sphere that holds the route, with no tracking of where in it the creature is; the spawn sits in every cell
////   the sphere touches, and each spawn is found once however many cells it is in; no ring holds it in this step.
//// - The numbers of the rows below are the Design's: the sphere's centre C = (0, 0, 0), R = 200, the spawn point
////   S = (150, 0, 0) on the route, so a player 1,200 from C is 1,350 from S: a point spawn at S would not be seen.

import genesis_prime/data/table/id.{type PrerequisiteId, PrerequisiteId}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message.{Join, Moved} as map_message
import genesis_prime/platform/address/generation.{type Generation}
import genesis_prime/platform/step/step.{
  type QuietServiceStep, Asked, CallerId, ConnectionId, OwnEvent, Started, Told,
  WatchId,
}
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/spawn_cell
import genesis_prime/shared/unit/unit_news
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set.{type Set}
import map/map_support
import qcheck
import shared/creature/spawn_support
import support/join_support
import support/map_spawn_support as spawns
import support/place_support
import support/route_walk_support as route_support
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
  started_all(spawns_all: [spawn], routed:)
}

fn join(
  state state: State,
  connection connection: Int,
  place place: Place,
  elapsed_ms elapsed_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  joined(
    state:,
    connection:,
    place:,
    elapsed_ms:,
    alive: True,
    hidden: set.new(),
  )
}

/// A join of a player alive or dead, for whom these visibility prerequisites fail.
fn joined(
  state state: State,
  connection connection: Int,
  place place: Place,
  elapsed_ms elapsed_ms: Int,
  alive alive: Bool,
  hidden hidden: Set(PrerequisiteId),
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
        alive:,
        hidden:,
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

/// A hostile Dagun at S = (150, 0, 0) that walks the route whose sphere is centred at C = (0, 0, 0), R = 200: its
/// gate is the sphere of radius 265 around C (R, `aggro_range` 10, `leash_range` 55).
fn dagun() -> creature_spawn.Spawn {
  spawn_support.dagun(number: 1, x: 150.0)
}

/// A map of these spawns, started: spawn 1 found through the route's sphere of centre (0, 0, 0) and radius 200
/// when `routed`, and the others as points.
fn started_all(
  spawns_all spawns_all: List(creature_spawn.Spawn),
  routed routed: Bool,
) -> State {
  let world =
    spawn.routed_world_spawns(
      spawns: spawns_all,
      objects: [],
      bound_of: fn(id, _) {
        case routed && id == SpawnId(1) {
          True ->
            Some(spawn.RouteBound(
              centre: at(x: 0.0, y: 0.0, z: 0.0),
              radius: 200.0,
            ))
          False -> None
        }
      },
    )
  let state = map_support.with_world(incarnation: 1, world:)
  let #(state, _) =
    spawns.feed(state:, at_ms: started_at_ms, event: OwnEvent(Started))
  state
}

/// The routed `spawn_1` and its map with the creature running for a keeper: connection 9, still loading, 1,000 from
/// C, so it sees the route's sphere and stands outside the gate. The players a test joins are told what a Live
/// creature is told.
fn kept(spawns_all spawns_all: List(creature_spawn.Spawn)) -> State {
  let #(state, _) =
    join(
      state: started_all(spawns_all:, routed: True),
      connection: 9,
      place: at(x: -800.0, y: 0.0, z: 0.0),
      elapsed_ms: 500,
    )
  state
}

/// What a step tells creatures of the rings, as `Approached by 1` and `Withdrew by 1`, in the order sent.
fn told(taken taken: QuietServiceStep(map_message.Outgoing)) -> List(String) {
  list.map(spawns.ring_sends(taken), fn(sent) { sent.1 })
}

/// A row of the gate's table: a player at `place`, alive or dead, stealthed or not, for whom these prerequisites
/// fail, who has sent ready or is still loading, and whether the gate of `spawn` holds it.
type Gate {
  Gate(
    name: String,
    spawn: creature_spawn.Spawn,
    place: Place,
    alive: Bool,
    hidden: Set(PrerequisiteId),
    stealthed: Bool,
    ready: Bool,
    holds: Bool,
  )
}

fn gate(name name: String, place place: Place, holds holds: Bool) -> Gate {
  Gate(
    name:,
    spawn: dagun(),
    place:,
    alive: True,
    hidden: set.new(),
    stealthed: False,
    ready: True,
    holds:,
  )
}

/// What the creature is told when the player of the row joins and then sends ready (or, still loading, moves).
fn told_of(row row: Gate) -> List(String) {
  let #(state, _) =
    joined(
      state: kept(spawns_all: [row.spawn]),
      connection: 1,
      place: row.place,
      elapsed_ms: 1000,
      alive: row.alive,
      hidden: row.hidden,
    )
  let state = case row.stealthed {
    True -> {
      let #(state, _) =
        spawns.stealth(
          state:,
          at_ms: started_at_ms + 1005,
          connection: 1,
          stealthed: True,
        )
      state
    }
    False -> state
  }
  let #(_, taken) = case row.ready {
    True -> spawns.ready(state:, at_ms: started_at_ms + 1010, connection: 1)
    False -> move(state:, connection: 1, place: row.place, elapsed_ms: 1010)
  }
  told(taken:)
}

/// The Start Arrow's visibility prerequisite, which the rows hide a Dagun by.
const arrow_prerequisite = 41_803

pub fn a_routed_spawn_gate_holds_a_player_within_the_bound_and_the_pad_test() -> Nil {
  use <- owned_test.run(60_000)
  let hidden_dagun =
    creature_spawn.Spawn(
      ..dagun(),
      visibility: Some(PrerequisiteId(arrow_prerequisite)),
    )
  list.each(
    [
      gate("at the centre C", at(x: 0.0, y: 0.0, z: 0.0), True),
      gate(
        "exactly R + 65 = 265: inclusive",
        at(x: 265.0, y: 0.0, z: 0.0),
        True,
      ),
      gate("265.1: out", at(x: 265.1, y: 0.0, z: 0.0), False),
      gate(
        "260, in the next 256-unit cell, whose own cell does not hold the sphere",
        at(x: 260.0, y: 0.0, z: 0.0),
        True,
      ),
      gate(
        "-250: 400 from the spawn point S, 250 from C",
        at(x: -250.0, y: 0.0, z: 0.0),
        True,
      ),
      gate("265 above C: height counts", at(x: 0.0, y: 265.0, z: 0.0), True),
      gate(
        "270 above C, 70 above the bound: out in three dimensions",
        at(x: 0.0, y: 270.0, z: 0.0),
        False,
      ),
      gate("265 along z", at(x: 0.0, y: 0.0, z: 265.0), True),
      Gate(
        ..gate("a Friendly creature", at(x: 0.0, y: 0.0, z: 0.0), False),
        spawn: spawn_support.battle_beast(number: 1, x: 150.0),
      ),
      Gate(
        ..gate("a stealthed player", at(x: 0.0, y: 0.0, z: 0.0), False),
        stealthed: True,
      ),
      Gate(
        ..gate("a dead player", at(x: 0.0, y: 0.0, z: 0.0), False),
        alive: False,
      ),
      Gate(
        ..gate("a player still loading", at(x: 0.0, y: 0.0, z: 0.0), False),
        ready: False,
      ),
      Gate(
        ..gate(
          "a creature hidden from the player",
          at(x: 0.0, y: 0.0, z: 0.0),
          False,
        ),
        spawn: hidden_dagun,
        hidden: set.from_list([PrerequisiteId(arrow_prerequisite)]),
      ),
      Gate(
        ..gate(
          "a creature shown to the player",
          at(x: 0.0, y: 0.0, z: 0.0),
          True,
        ),
        spawn: hidden_dagun,
      ),
    ],
    fn(row) {
      assert told_of(row:)
        == case row.holds {
          True -> ["Approached by 1"]
          False -> []
        }
        as { row.name <> ": the gate holds the player when it is told" }
    },
  )
}

pub fn entering_the_gate_sends_approached_once_and_leaving_sends_withdrew_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) =
    join(
      state: kept(spawns_all: [dagun()]),
      connection: 1,
      place: at(x: -400.0, y: 0.0, z: 0.0),
      elapsed_ms: 1000,
    )
  let #(state, readied) =
    spawns.ready(state:, at_ms: started_at_ms + 1010, connection: 1)
  assert told(taken: readied) == []
    as "ready 400 from C: out of the gate, nothing to tell"
  let #(state, entered) =
    move(
      state:,
      connection: 1,
      place: at(x: -200.0, y: 0.0, z: 0.0),
      elapsed_ms: 2000,
    )
  assert told(taken: entered) == ["Approached by 1"]
    as "the move into the gate sends one Approached"
  let #(state, left) =
    move(
      state:,
      connection: 1,
      place: at(x: -400.0, y: 0.0, z: 0.0),
      elapsed_ms: 3000,
    )
  assert told(taken: left) == ["Withdrew by 1"]
    as "the move out of the gate sends one Withdrew"
  let #(_, outside) =
    move(
      state:,
      connection: 1,
      place: at(x: -410.0, y: 0.0, z: 0.0),
      elapsed_ms: 4000,
    )
  assert told(taken: outside) == [] as "a move outside the gate sends nothing"
}

/// The `Approached` the step sends, with its place's x and its sequence number.
fn approaches(
  taken taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, Float, Int)) {
  list.filter_map(spawns.sends(taken), fn(sent) {
    case sent.1 {
      map_message.Approached(member: step.RingMember(place:, seq:, ..)) ->
        case sent.0 {
          step.Creature(unit_id:, ..) ->
            Ok(#(unit_id, start_place.x(place), seq))
          _ -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

pub fn a_player_moving_inside_the_gate_sends_approached_on_every_move_with_its_place_and_seq_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spawn 2 is a point Dagun at x = 100: a player at 100 to 105 stands in its ring of 10 and in the gate of spawn 1.
  let state =
    kept(spawns_all: [dagun(), spawn_support.dagun(number: 2, x: 100.0)])
  let #(routed_unit, _) = spawns.creature_of(state:, spawn: 1)
  let #(point_unit, _) = spawns.creature_of(state:, spawn: 2)
  let #(state, _) =
    join(
      state:,
      connection: 1,
      place: at(x: 100.0, y: 0.0, z: 0.0),
      elapsed_ms: 1000,
    )
  let #(state, readied) =
    spawns.ready(state:, at_ms: started_at_ms + 1010, connection: 1)
  assert spawns.ring_sends(readied)
    == [
      #(routed_unit, "Approached by 1"),
      #(point_unit, "Approached by 1"),
    ]
    as "at ready the player is in both rings: one Approached to each"
  let #(_, final) =
    list.fold(
      [#(2000, 101.0), #(3000, 102.0), #(4000, 103.5)],
      #(state, []),
      fn(held, move_to) {
        let #(state, seen) = held
        let #(state, taken) =
          move(
            state:,
            connection: 1,
            place: at(x: move_to.1, y: 0.0, z: 0.0),
            elapsed_ms: move_to.0,
          )
        assert spawns.ring_sends(taken) == [#(routed_unit, "Approached by 1")]
          as "a move inside both rings sends the routed creature one Approached and the point creature none"
        #(state, list.append(seen, approaches(taken:)))
      },
    )
  assert final
    == [
      #(routed_unit, 101.0, 2000),
      #(routed_unit, 102.0, 3000),
      #(routed_unit, 103.5, 4000),
    ]
    as "each carries the place of its move and its sequence number"
}

pub fn ready_stealth_and_life_changes_follow_the_gate_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) =
    join(
      state: kept(spawns_all: [dagun()]),
      connection: 1,
      place: at(x: 100.0, y: 0.0, z: 0.0),
      elapsed_ms: 1000,
    )
  let #(state, readied) =
    spawns.ready(state:, at_ms: started_at_ms + 1010, connection: 1)
  assert told(taken: readied) == ["Approached by 1"]
    as "ready inside the gate: one Approached"
  let #(state, hidden) =
    spawns.stealth(
      state:,
      at_ms: started_at_ms + 2000,
      connection: 1,
      stealthed: True,
    )
  assert told(taken: hidden) == ["Withdrew by 1"]
    as "stealth: the gate holds no one, one Withdrew"
  let #(state, stealthy) =
    move(
      state:,
      connection: 1,
      place: at(x: 110.0, y: 0.0, z: 0.0),
      elapsed_ms: 3000,
    )
  assert told(taken: stealthy) == []
    as "a move while stealthed inside the gate: nothing"
  let #(state, shown) =
    spawns.stealth(
      state:,
      at_ms: started_at_ms + 4000,
      connection: 1,
      stealthed: False,
    )
  assert told(taken: shown) == ["Approached by 1"]
    as "leaving stealth inside the gate: one Approached"
  let #(state, died) =
    spawns.life(
      state:,
      at_ms: started_at_ms + 5000,
      connection: 1,
      alive: False,
    )
  assert spawns.ring_and_death_sends(died) |> list.map(fn(sent) { sent.1 })
    == ["PlayerDied by 1"]
    as "death: PlayerDied and no Withdrew"
  let #(state, dead) =
    move(
      state:,
      connection: 1,
      place: at(x: 120.0, y: 0.0, z: 0.0),
      elapsed_ms: 6000,
    )
  assert told(taken: dead) == [] as "a move while dead inside the gate: nothing"
  let #(_, woke) =
    spawns.life(state:, at_ms: started_at_ms + 7000, connection: 1, alive: True)
  assert told(taken: woke) == ["Approached by 1"]
    as "waking inside the gate: one Approached"
}

/// A map of the routed Dagun with four players that see it: 1 at x = 160 and 2 at x = -100, ready and inside the
/// gate; 3 at x = -1000, ready and outside it; 4 at x = 100, inside it and still loading. The creature is Live.
fn four_players() -> State {
  let state =
    list.fold(
      [
        #(1, 160.0, True),
        #(2, -100.0, True),
        #(3, -1000.0, True),
        #(4, 100.0, False),
      ],
      started_all(spawns_all: [dagun()], routed: True),
      fn(state, player) {
        let #(state, _) =
          join(
            state:,
            connection: player.0,
            place: at(x: player.1, y: 0.0, z: 0.0),
            elapsed_ms: 1000 + player.0 * 10,
          )
        case player.2 {
          True -> {
            let #(state, _) =
              spawns.ready(
                state:,
                at_ms: started_at_ms + 1005 + player.0 * 10,
                connection: player.0,
              )
            state
          }
          False -> state
        }
      },
    )
  state
}

fn connections(start start: step.CreatureStart) -> List(Int) {
  spawns.ring_of(start:)
}

pub fn a_spawn_without_a_live_creature_keeps_the_gate_and_tells_the_start_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = four_players()
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  // Respawning: the gate follows the players while the spawn waits, and the start carries it as its ring.
  let #(respawning, _) = spawns.expired(state:, at_ms: 7000, unit_id:, life:)
  assert map.spawn_state(state: respawning, spawn: SpawnId(1))
    == Ok(map.Respawning(unit_id:, life:))
  let #(respawning, quiet) =
    move(
      state: respawning,
      connection: 3,
      place: at(x: -250.0, y: 0.0, z: 0.0),
      elapsed_ms: 2300,
    )
  assert told(taken: quiet) == []
    as "a spawn that is Respawning is told nothing of a player entering its gate"
  let #(respawning, _) =
    move(
      state: respawning,
      connection: 2,
      place: at(x: -400.0, y: 0.0, z: 0.0),
      elapsed_ms: 2400,
    )
  let #(_, restarted) =
    spawns.creature_ended(state: respawning, at_ms: 7100, watch: WatchId(life))
  let assert [#(_, next)] = spawns.starts(restarted)
  assert connections(start: next) == [1, 3]
    as "the respawn's start carries the ready, living, unstealthed players in the gate as of its start, in connection order"
  assert told(taken: restarted) == []
    as "and no Approached follows: RingAtStart carries them"
  // A retired life: no one sees the spawn, the sweep retires it, two players come back into the gate while it ends.
  let away =
    list.fold([1, 2, 3, 4], state, fn(state, connection) {
      let #(state, _) =
        move(
          state:,
          connection:,
          place: at(x: 9000.0, y: 0.0, z: 0.0),
          elapsed_ms: 2000 + connection * 10,
        )
      state
    })
  let #(retiring, _) = spawns.sweep(state: away, at_ms: 80_000)
  assert map.spawn_state(state: retiring, spawn: SpawnId(1))
    == Ok(map.Retiring(unit_id:, life:))
  let back =
    list.fold(
      [#(1, 160.0), #(2, -100.0), #(4, 100.0)],
      retiring,
      fn(state, player) {
        let #(state, _) =
          move(
            state:,
            connection: player.0,
            place: at(x: player.1, y: 0.0, z: 0.0),
            elapsed_ms: 80_050 + player.0,
          )
        state
      },
    )
  let #(_, retired) =
    spawns.creature_ended(state: back, at_ms: 80_100, watch: WatchId(life))
  let assert [#(_, next)] = spawns.starts(retired)
  assert connections(start: next) == []
    && told(taken: retired) == ["Approached by 1", "Approached by 2"]
    as "a retired life's restart: an empty ring and one Approached for each ready player in the gate (not the one still loading)"
  // A crash: the spawn waits for its restart; the start sends the same.
  let #(crashed, _) =
    spawns.creature_ended(state:, at_ms: 7000, watch: WatchId(life))
  assert map.spawn_state(state: crashed, spawn: SpawnId(1))
    == Ok(map.WaitingForRestart)
  let #(_, restarted) =
    spawns.feed(
      state: crashed,
      at_ms: 7000 + map_support.respawn_ms,
      event: OwnEvent(step.ServiceTimerFired(timer: step.TimerId(1))),
    )
  let assert [#(_, next)] = spawns.starts(restarted)
  assert connections(start: next) == []
    && told(taken: restarted) == ["Approached by 1", "Approached by 2"]
    as "a crashed life's restart: an empty ring and one Approached for each ready player in the gate"
  // A restart that fails leaves the spawn Failed: it holds the gate, tells no one and never starts again.
  let #(respawning, _) = spawns.expired(state:, at_ms: 7000, unit_id:, life:)
  let #(respawning, ended) =
    spawns.creature_ended(state: respawning, at_ms: 7100, watch: WatchId(life))
  let assert [#(next_watch, _)] = spawns.starts(ended)
  let #(failed, _) =
    spawns.creature_not_started(
      state: respawning,
      at_ms: 7101,
      watch: next_watch,
      reason: "the creature supervisor is not running",
    )
  assert map.spawn_state(state: failed, spawn: SpawnId(1)) == Ok(map.Failed)
  let #(_, moved) =
    move(
      state: failed,
      connection: 1,
      place: at(x: 150.0, y: 0.0, z: 0.0),
      elapsed_ms: 8000,
    )
  assert told(taken: moved) == [] && spawns.starts(moved) == []
    as "a Failed spawn is told nothing and does not start again"
}

pub fn a_routed_spawn_in_four_cells_is_told_once_per_move_test() -> Nil {
  use <- owned_test.run(60_000)
  // The route's circle of radius 100 around the corner of four cells (256, 256) puts the spawn in all four, and a
  // gate query that reaches all four lists it once, so a move inside is told once.
  let centre = at(x: 256.0, y: 0.0, z: 256.0)
  let routed_spawn = creature_spawn.Spawn(..dagun(), place: centre)
  let world =
    spawn.routed_world_spawns(
      spawns: [routed_spawn],
      objects: [],
      bound_of: fn(_, _) { Some(spawn.RouteBound(centre:, radius: 100.0)) },
    )
  let state = map_support.with_world(incarnation: 1, world:)
  let #(state, _) =
    spawns.feed(state:, at_ms: started_at_ms, event: OwnEvent(Started))
  let #(state, _) =
    join(
      state:,
      connection: 1,
      place: at(x: 300.0, y: 0.0, z: 300.0),
      elapsed_ms: 1000,
    )
  let #(unit_id, _) = spawns.creature_of(state:, spawn: 1)
  let #(state, readied) =
    spawns.ready(state:, at_ms: started_at_ms + 1010, connection: 1)
  assert spawns.ring_sends(readied) == [#(unit_id, "Approached by 1")]
    as "ready inside the gate: one Approached, though the spawn is in four cells"
  let #(state, first) =
    move(
      state:,
      connection: 1,
      place: at(x: 240.0, y: 0.0, z: 250.0),
      elapsed_ms: 2000,
    )
  assert spawns.ring_sends(first) == [#(unit_id, "Approached by 1")]
    as "a move in the cell below and left of the corner: one"
  let #(state, second) =
    move(
      state:,
      connection: 1,
      place: at(x: 421.0, y: 0.0, z: 256.0),
      elapsed_ms: 3000,
    )
  assert spawns.ring_sends(second) == [#(unit_id, "Approached by 1")]
    as "exactly R + 65 = 165 from the centre, two cells over: one"
  let #(_, out) =
    move(
      state:,
      connection: 1,
      place: at(x: 421.1, y: 0.0, z: 256.0),
      elapsed_ms: 4000,
    )
  assert spawns.ring_sends(out) == [#(unit_id, "Withdrew by 1")]
    as "165.1 from the centre: out, one Withdrew"
}

pub fn the_gate_is_inside_the_sight_sphere_test() -> Nil {
  use <- owned_test.run(120_000)
  // The sphere of sight holds the bound plus 1,024, the gate the bound plus 65: a player at the gate's edge sees the
  // spawn, so its viewer exists before the notice. 1,365 is the largest bound of the route rows' gates (1,430 less
  // the pad) the measurement of issue 1719 found.
  use #(radius, direction) <- qcheck.given(qcheck.tuple2(
    qcheck.bounded_int(from: 1, to: 1365),
    qcheck.bounded_int(from: 0, to: 5),
  ))
  let reach = int.to_float(radius + 65)
  let place = case direction {
    0 -> at(x: reach, y: 0.0, z: 0.0)
    1 -> at(x: 0.0 -. reach, y: 0.0, z: 0.0)
    2 -> at(x: 0.0, y: reach, z: 0.0)
    3 -> at(x: 0.0, y: 0.0 -. reach, z: 0.0)
    4 -> at(x: 0.0, y: 0.0, z: reach)
    _ -> at(x: 0.0, y: 0.0, z: 0.0 -. reach)
  }
  let centre = at(x: 0.0, y: 0.0, z: 0.0)
  let world =
    spawn.routed_world_spawns(
      spawns: [creature_spawn.Spawn(..dagun(), place: centre)],
      objects: [],
      bound_of: fn(_, _) {
        Some(spawn.RouteBound(centre:, radius: int.to_float(radius)))
      },
    )
  let state = map_support.with_world(incarnation: 1, world:)
  let #(state, _) =
    spawns.feed(state:, at_ms: started_at_ms, event: OwnEvent(Started))
  let #(state, joined) = join(state:, connection: 1, place:, elapsed_ms: 1000)
  assert list.length(spawns.starts(joined)) == 1
    as "the player at the gate's edge sees the spawn, so its creature starts for it"
  let #(_, readied) =
    spawns.ready(state:, at_ms: started_at_ms + 1010, connection: 1)
  assert told(taken: readied) == ["Approached by 1"]
    as "and the gate holds it at the edge, R + 65"
}

pub fn a_player_leaving_the_map_or_teleporting_out_of_the_gate_withdraws_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let inside = fn() {
    let #(state, _) =
      join(
        state: kept(spawns_all: [dagun()]),
        connection: 1,
        place: at(x: 100.0, y: 0.0, z: 0.0),
        elapsed_ms: 1000,
      )
    let #(state, _) =
      spawns.ready(state:, at_ms: started_at_ms + 1010, connection: 1)
    state
  }
  let #(unit_id, _) = spawns.creature_of(state: inside(), spawn: 1)
  // G-1: leaving the map: the creature is told Unseen (which drops the player from its near set and threats), no
  // Withdrew follows.
  let #(_, left) = spawns.leave(state: inside(), at_ms: 5000, connection: 1)
  assert spawns.creature_sends(left)
    |> list.filter(fn(sent) { sent.0 == unit_id })
    |> list.map(fn(sent) { sent.1 })
    == ["Unseen by 1", "CasterGone by 1"]
    as "G-1: a player in the gate that leaves the map: the creature is told Unseen and CasterGone, and no Withdrew follows"
  // G-2: a teleport out of the gate but inside sight: Withdrew only.
  let #(_, near) =
    move(
      state: inside(),
      connection: 1,
      place: at(x: -600.0, y: 0.0, z: 0.0),
      elapsed_ms: 5000,
    )
  assert told(taken: near) == ["Withdrew by 1"]
    as "G-2: a teleport out of the gate but still in sight: one Withdrew"
  // G-2: a teleport out of sight: the creature is told Unseen and Withdrew.
  let #(_, far) =
    move(
      state: inside(),
      connection: 1,
      place: at(x: 9000.0, y: 0.0, z: 0.0),
      elapsed_ms: 5000,
    )
  assert told(taken: far) == ["Withdrew by 1"]
    && list.contains(
      list.map(spawns.creature_sends(far), fn(sent) { sent.1 }),
      "Unseen by 1",
    )
    as "G-2: a teleport out of sight: Unseen and one Withdrew"
}

pub fn a_spawn_is_routed_for_the_map_exactly_when_its_creature_patrols_test() -> Nil {
  use <- owned_test.run(60_000)
  // The map's `routed` is a bound in the world's spawns and the creature's `Fighter.patrols` is a route key in the
  // book (`creature_route_book.key_of`); both come from the one book at the load, so a spawn is in both or neither.
  let book =
    route_support.book_of([route_support.plain(spawn: 1, mode: 1, speed: 0.5)])
  let key =
    spawn_support.key_in_routed(
      world_id: route_support.world_id,
      spawns: [
        spawn_support.beast_at(number: 1, place: at(x: 0.0, y: 0.0, z: 0.0)),
        spawn_support.beast_at(number: 2, place: at(x: 500.0, y: 0.0, z: 0.0)),
      ],
      book:,
      respawn_ms: 1000,
    )
  let world = content_spawn.world(key:, world_id: route_support.world_id)
  list.each([1, 2], fn(number) {
    assert dict.has_key(world.bounds, SpawnId(number))
      == option.is_some(creature_route_book.key_of(
        content: key,
        spawn_id: number,
      ))
      as {
        "spawn "
        <> int.to_string(number)
        <> ": routed for the map and patrolling for its creature agree"
      }
  })
  assert dict.has_key(world.bounds, SpawnId(1))
    && !dict.has_key(world.bounds, SpawnId(2))
    as "the spawn with a route is routed and the one without is not"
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
