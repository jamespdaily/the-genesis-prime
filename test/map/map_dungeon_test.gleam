//// What stays dead in a dungeon's copy (`genesis_prime/map/map` and
//// `genesis_prime/map/dungeon_copy`), run as the pure rule it is: inputs in, new state and
//// effects out, the clock driven through the inputs' times. Expected values come from
//// these places.
//// - `World 1336`: the Ruins of Kel Voreth, type 11, a dungeon. World 3460 is an open world.
//// - Another server keeps what is killed in an instance dead until the instance resets
////   (bezgelor), and resets an empty one after 10 minutes: 600,000 ms, this project's marked
////   guess, counted from the last player's leave.
//// - The server's test maps: a creature that crashed waits 60 s, and a creature no player
////   sees for 60 s is told to retire.

import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEvent, ServiceTimerFired, Started, TimerId, WatchId,
}
import gleam/list
import map/map_support
import shared/creature/spawn_support
import support/map_spawn_support as spawns
import tools/owned_test

/// One character's copy of the dungeon.
const copy = MapId(world_id: 1336, instance: 7)

const open_world = MapId(world_id: 3460, instance: 0)

/// Ten minutes.
const reset_ms = 600_000

/// A map with spawns 1 and 2 and player 1 standing by both, whose join starts their
/// creatures.
fn entered(map map: MapId) -> State {
  let state =
    map_support.in_map(map:, spawns: [
      spawn_support.battle_beast(number: 1, x: 100.0),
      spawn_support.battle_beast(number: 2, x: 110.0),
    ])
  let #(state, _) = spawns.feed(state:, at_ms: 5000, event: OwnEvent(Started))
  spawns.join(state:, at_ms: 6000, connection: 1, x: 95.0).0
}

/// The state after the creature of spawn 1 told its map it was killed.
fn kill(state state: State, at_ms at_ms: Int) -> State {
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  spawns.slain(state:, at_ms:, unit_id:, life:).0
}

/// The creature of spawn 1 ends, as its corpse timer's stop or a crash ends it.
fn end(
  state state: State,
  at_ms at_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(_, life) = spawns.creature_of(state:, spawn: 1)
  spawns.creature_ended(state:, at_ms:, watch: WatchId(life))
}

/// The creature of spawn 1 lies dead until its corpse timer and ends.
fn expire(
  state state: State,
  at_ms at_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  end(state: spawns.expired(state:, at_ms:, unit_id:, life:).0, at_ms:)
}

/// Spawn 1's restart timer fires.
fn restart_due(
  state state: State,
  at_ms at_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(ServiceTimerFired(timer: TimerId(1))),
  )
}

/// The player walks out of sight of both spawns and back.
fn seen_again(
  state state: State,
  at_ms at_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(state, _) = spawns.move(state:, at_ms:, connection: 1, x: spawns.far)
  spawns.move(state:, at_ms: at_ms + 1, connection: 1, x: 95.0)
}

/// The spawns a step starts a creature at.
fn started(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(spawn_source.SpawnSource) {
  list.map(spawns.starts(taken), fn(start) { { start.1 }.spawn })
}

const first = spawn_source.Stored(id: SpawnId(1))

fn dormant(state: State) -> Bool {
  map.spawn_state(state:, spawn: SpawnId(1)) == Error(Nil)
}

pub fn a_slain_spawn_of_a_dungeon_copy_is_not_started_again_test() -> Nil {
  use <- owned_test.run(30_000)
  let state = entered(map: copy)

  // Its respawn time passes with the player beside it, then it is seen again.
  let #(dead, taken) = expire(state: kill(state:, at_ms: 7000), at_ms: 67_000)
  assert started(taken) == [] && dormant(dead) as "no next life"
  let #(_, taken) = seen_again(state: dead, at_ms: 68_000)
  assert started(taken) == [] as "nor when the player comes into sight again"

  // Killed while the map retires it: the Slain is taken before the end.
  let #(away, _) =
    spawns.move(state:, at_ms: 7000, connection: 1, x: spawns.far)
  let #(retiring, _) = spawns.sweep(state: away, at_ms: 80_000)
  let #(back, _) =
    spawns.move(
      state: kill(state: retiring, at_ms: 80_010),
      at_ms: 80_020,
      connection: 1,
      x: 95.0,
    )
  let #(dead, taken) = end(state: back, at_ms: 80_030)
  assert started(taken) == [] && dormant(dead) as "a retiring creature killed"

  // Killed while a use releases it: the release time's timer starts nothing.
  let #(unit_id, _) = spawns.creature_of(state:, spawn: 1)
  let #(releasing, _) = spawns.released(state:, at_ms: 7000, unit_id:)
  let #(waiting, _) =
    end(state: kill(state: releasing, at_ms: 7010), at_ms: 7020)
  let #(dead, taken) = restart_due(state: waiting, at_ms: 37_020)
  assert started(taken) == [] && dormant(dead) as "a released creature killed"

  // The creature crashes after its Slain.
  let #(waiting, _) = end(state: kill(state:, at_ms: 7000), at_ms: 7010)
  let #(dead, taken) = restart_due(state: waiting, at_ms: 67_010)
  assert started(taken) == [] && dormant(dead) as "a crash after the kill"
}

pub fn a_slain_of_an_old_life_or_in_a_shared_world_changes_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  list.each(
    [
      #("a Slain of another life", copy, 0, 1),
      #("a Slain of another unit", copy, 1, 0),
      #("a creature of a shared world still respawns", open_world, 0, 0),
    ],
    fn(row) {
      let #(reason, map, unit_off, life_off) = row
      let state = entered(map:)
      let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
      let #(state, _) =
        spawns.slain(
          state:,
          at_ms: 7000,
          unit_id: unit_id + unit_off,
          life: life + life_off,
        )
      let #(_, taken) = expire(state:, at_ms: 67_000)
      assert started(taken) == [first] as reason
    },
  )
}

pub fn a_wipe_keeps_the_dungeons_slain_spawns_slain_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, _) =
    expire(state: kill(state: entered(map: copy), at_ms: 7000), at_ms: 8000)
  // The player dies, releases and comes back.
  let #(state, _) =
    spawns.life(state:, at_ms: 9000, connection: 1, alive: False)
  let #(state, _) = spawns.leave(state:, at_ms: 9100, connection: 1)
  let #(state, taken) = spawns.join(state:, at_ms: 9200, connection: 1, x: 95.0)
  assert started(taken) == [] && dormant(state)
}

pub fn a_copy_empty_for_ten_minutes_starts_its_slain_spawns_again_test() -> Nil {
  use <- owned_test.run(30_000)
  let killed = kill(state: entered(map: copy), at_ms: 7000)
  let #(dead, _) = expire(state: killed, at_ms: 8000)
  let #(empty, _) = spawns.leave(state: dead, at_ms: 10_000, connection: 1)
  let join = fn(state, at_ms, connection) {
    spawns.join(state:, at_ms:, connection:, x: 95.0)
  }

  let #(_, taken) = join(empty, 10_000 + reset_ms - 1, 1)
  assert started(taken) == [] as "1 ms short of ten minutes: still dead"
  let #(_, taken) = join(empty, 10_000 + reset_ms, 1)
  assert started(taken) == [first] as "ten minutes: the copy is fresh"

  // The time counts from the last leave, and only while nobody is inside.
  let #(back, _) = join(empty, 11_000, 1)
  let #(_, taken) = join(back, 10_000 + reset_ms, 1)
  assert started(taken) == [] as "a second join of a player still inside"
  let #(_, taken) = join(back, 10_000 + reset_ms, 2)
  assert started(taken) == [] as "a join while another player is inside"
  let #(left_again, _) =
    spawns.leave(state: back, at_ms: 500_000, connection: 1)
  let #(_, taken) = join(left_again, 10_000 + reset_ms, 1)
  assert started(taken) == [] as "the time counts from the last leave"

  // A restart timer of the slain spawn that fires after the reset starts it.
  let #(waiting, _) = end(state: killed, at_ms: 8000)
  let #(empty, _) = spawns.leave(state: waiting, at_ms: 10_000, connection: 1)
  let #(fresh, taken) = join(empty, 10_000 + reset_ms, 1)
  assert started(taken) == [] as "the spawn still waits for its timer"
  let #(_, taken) = restart_due(state: fresh, at_ms: 10_001 + reset_ms)
  assert started(taken) == [first]
}
