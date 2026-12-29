//// What stays dead in a dungeon's copy (`genesis_prime/map/map` and
//// `genesis_prime/map/dungeon_copy`), run as the pure rule it is: inputs in, new state and
//// effects out, the clock driven through the inputs' times. Expected values come from
//// these places.
//// - `World 1336`: the Ruins of Kel Voreth, type 11, a dungeon. World 3460 is an open world.
//// - bezgelor keeps what is killed in an instance dead until the instance resets, and
////   resets an empty one after 10 minutes: 600,000 ms, a marked guess, counted here from the
////   last player's leave.
//// - Kel Voreth's doors: Creature2 32778 (Grond's Gate) opens on objective 445, the Blood Pit;
////   32779 (to the second act) on 444, Grond; 54221 (the force field) on 446, Drokk; and
////   34155 (the walls around Drokk and Trogun) stands open. The pairing is bezgelor's.
////   Stand state 3 is closed and 4 open (`genesis_prime/shared/creature/static_object`).
//// - The server's test maps: a creature that crashed waits 60 s, and a creature no player
////   sees for 60 s is told to retire.
//// - `opcode.0x153`: the client's Reset asks for the instance to be reset. A copy is in use
////   while a player is inside or starting, and for ten minutes after the last one (the issue's
////   decision); only an empty copy is reset.
//// - The issue's decision that a login never uses old coordinates in another copy: a copy is
////   in use for a login only if it was made new (its map's start, a reset) before the login's
////   save, and not at the same millisecond.
//// - `World 1232`: Infestation, whose event 95 the map runs: the three vents (objective 228,
////   Creature2 22493), then six breaches (1007, 36844), the Medical Bay (1438), its supplies
////   (230, 22489), then the parasites (229, 22669) and their boss (1500, 26833). The client
////   holds no rule for what a map stores back: that the breaches and the parasites stand
////   only once their goal is open is the issue's decision. WorldLocation2 33174 (-0.2, 87.6)
////   and 32902 (-34.5, 69.1) are the circles of objectives 1005 and 1438.
//// - `World 3180`: Fragment Zero, whose event 680 the map runs. Its goals and the Creature2
////   of each are those of `map/fragment_zero_event_test`; the ambushers (4425), Captain Hugo
////   of objectives 4445, 4641 and 4642 (67961, 68886, 68854) stand only once their goal is
////   open (this project's guesses), and the two talks are told as `TalkedInCopy`, which
////   names the unit the player clicked. Creature2 65769 is the airlocks' iris door, each
////   unit claiming one prop of the client's map files.

import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/public_event_objective_status.{
  Active, Failed, Succeeded,
}
import genesis_prime/data/table/id.{type Creature2Id, Creature2Id, Spell4Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/map.{type State}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/step/step.{
  type QuietServiceStep, Asked, CallerId, ConnectionId, OwnEvent,
  ServiceTimerFired, Started, TimerId, UnitNotStarted, WatchId,
}
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_spawn.{type Spawn, Spawn}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{
  type DoorStand, type StaticObject, DoorOpen, StaticObject,
}
import genesis_prime/shared/public_event/news.{
  type News, Ended, ObjectiveChanged,
}
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news.{CreatureAppeared, CreatureMoved}
import genesis_prime/unit/creature/creature
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support
import support/creature_news_support
import support/map_spawn_support as spawns
import support/place_support
import support/public_event_support as news_of
import tools/owned_test
import unit/cast/cast_support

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
  spawns.slay(state:, at_ms:, spawn: 1).0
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

/// Three gladiators of the Blood Pit (spawns 1, 2 and 6), Grond, Drokk and Trogun (3, 4
/// and 5).
fn bosses() -> List(Spawn) {
  list.index_map(
    [51_068, 51_068, 32_534, 32_536, 32_531, 51_068],
    fn(creature_id, i) {
      Spawn(
        ..spawn_support.battle_beast(number: i + 1, x: 100.0 +. int.to_float(i)),
        creature_id: Creature2Id(creature_id),
        faction_id: 691,
      )
    },
  )
}

/// The copy with its bosses, started and with nobody in it.
fn bosses_copy() -> State {
  bosses_copy_with(objects: [])
}

/// As `bosses_copy`, with these static objects in it too.
fn bosses_copy_with(objects objects: List(StaticObject)) -> State {
  let state =
    map_support.in_map_with_objects(map: copy, spawns: bosses(), objects:)
  spawns.feed(state:, at_ms: 5000, event: OwnEvent(Started)).0
}

/// The copy with its bosses, and player 1 inside since 6000 and ready.
fn in_kel_voreth() -> State {
  spawns.arrive(state: bosses_copy(), at_ms: 6000, connection: 1, x: 95.0).0
}

/// What the connection is told when it arrives.
fn told_on_arrival(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
) -> List(News) {
  let #(state, taken) = spawns.arrive(state:, at_ms:, connection:, x: 95.0)
  news_of.noticed_to(taken, state, connection)
}

/// The Blood Pit's step with one kill, 1000 ms after the run started.
fn one_kill() -> List(News) {
  [ObjectiveChanged(news_of.kel_voreth_news(445, Active, 1, 1000))]
}

/// What a player who becomes ready at `at_ms` is sent of the run that has that one kill.
fn one_kill_join(at_ms: Int) -> List(News) {
  news_of.kel_voreth_join(at_ms - 6000, [
    news_of.kel_voreth_news(445, Active, 1, at_ms - 6000),
    news_of.kel_voreth_news(3202, Active, 0, at_ms - 6000),
  ])
}

pub fn a_slain_creature_stays_dead_and_counts_in_one_map_step_test() -> Nil {
  use <- owned_test.run(30_000)
  let state = in_kel_voreth()

  let #(state, taken) =
    news_of.relay_kill(
      state:,
      at_ms: 6500,
      spawn: 1,
      connection: 1,
      creature_id: 51_068,
      faction_id: 691,
    )
  assert news_of.noticed(taken) == []
    as "the killer's credit adds nothing to the event"

  let #(state, taken) = spawns.slay(state:, at_ms: 7000, spawn: 1)
  assert news_of.noticed_to(taken, state, 1) == one_kill()
  let #(state, taken) = spawns.slay(state:, at_ms: 7000, spawn: 1)
  assert news_of.noticed(taken) == [] as "the same kill told twice"
  let #(dead, taken) = expire(state:, at_ms: 7000)
  assert started(taken) == [] && dormant(dead) as "the spawn stays dead"

  let #(state, taken) = spawns.slay(state:, at_ms: 7000, spawn: 2)
  assert news_of.noticed_to(taken, state, 1)
    == [ObjectiveChanged(news_of.kel_voreth_news(445, Active, 2, 1000))]
    as "two spawns of one kind count as two"
}

pub fn a_fresh_dungeon_copy_has_a_fresh_event_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, _) = spawns.slay(state: in_kel_voreth(), at_ms: 7000, spawn: 1)
  let #(state, _) = expire(state:, at_ms: 8000)
  let #(empty, _) = spawns.leave(state:, at_ms: 10_000, connection: 1)

  let at_ms = 10_000 + reset_ms - 1
  let #(state, taken) =
    spawns.join(state: empty, at_ms:, connection: 1, x: 95.0)
  assert !list.contains(started(taken), first) as "still dead"
  let #(state, taken) = spawns.ready(state:, at_ms:, connection: 1)
  assert news_of.noticed_to(taken, state, 1) == one_kill_join(at_ms)
    as "1 ms short of ten minutes: the run stands"

  let at_ms = 10_000 + reset_ms
  let #(state, taken) =
    spawns.join(state: empty, at_ms:, connection: 1, x: 95.0)
  assert list.contains(started(taken), first) as "the spawn lives again"
  let #(state, taken) = spawns.ready(state:, at_ms:, connection: 1)
  assert news_of.noticed_to(taken, state, 1) == news_of.fresh_kel_voreth_join(0)
    as "and so does the run"
}

pub fn a_boss_that_failed_to_start_is_tried_again_after_the_reset_test() -> Nil {
  use <- owned_test.run(30_000)
  let state = in_kel_voreth()
  let #(_, life) = spawns.creature_of(state:, spawn: 5)
  let #(state, _) =
    spawns.creature_not_started(
      state:,
      at_ms: 6500,
      watch: WatchId(life),
      reason: "no memory",
    )
  let #(empty, _) = spawns.leave(state:, at_ms: 10_000, connection: 1)
  let trogun = spawn_source.Stored(id: SpawnId(5))

  let #(back, taken) =
    spawns.arrive(state: empty, at_ms: 11_000, connection: 1, x: 95.0)
  assert started(taken) == [] as "not while the copy stands"
  let #(left, _) = spawns.leave(state: back, at_ms: 20_000, connection: 1)
  let #(_, taken) =
    spawns.join(state: left, at_ms: 20_000 + reset_ms, connection: 1, x: 95.0)
  assert list.contains(started(taken), trogun)
}

pub fn a_wipe_and_a_relog_keep_the_dungeon_events_progress_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, _) = spawns.slay(state: in_kel_voreth(), at_ms: 7000, spawn: 1)
  // The player dies, releases and comes back.
  let #(state, _) =
    spawns.life(state:, at_ms: 9000, connection: 1, alive: False)
  let #(state, _) = spawns.leave(state:, at_ms: 9100, connection: 1)
  assert told_on_arrival(state:, at_ms: 9200, connection: 1)
    == one_kill_join(9200)
  // Its client goes, and a new connection brings it back.
  assert told_on_arrival(state:, at_ms: 60_000, connection: 2)
    == one_kill_join(60_000)
}

pub fn a_kill_made_before_the_first_player_is_ready_counts_when_it_is_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, _) =
    spawns.join(state: bosses_copy(), at_ms: 6000, connection: 1, x: 95.0)
  let #(state, _) = spawns.slay(state:, at_ms: 6500, spawn: 1)
  let #(state, taken) = spawns.ready(state:, at_ms: 7000, connection: 1)
  assert news_of.noticed_to(taken, state, 1)
    == list.append(news_of.fresh_kel_voreth_join(0), [
      ObjectiveChanged(news_of.kel_voreth_news(445, Active, 1, 0)),
    ])
}

/// How many times the step tells the connection that the event ended.
fn ends_told(
  taken: QuietServiceStep(map_message.Outgoing),
  state: State,
  connection: Int,
) -> Int {
  list.count(news_of.noticed_to(taken, state, connection), fn(item) {
    case item {
      Ended(..) -> True
      _ -> False
    }
  })
}

pub fn the_end_reaches_each_player_in_the_dungeon_once_dead_or_alive_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, _) =
    spawns.arrive(state: in_kel_voreth(), at_ms: 6100, connection: 2, x: 95.0)
  let #(state, _) =
    spawns.life(state:, at_ms: 6200, connection: 2, alive: False)

  // Trogun, Drokk and Grond, then the three of the Blood Pit, then a kill told again.
  list.fold(
    [#(5, 0), #(4, 0), #(3, 0), #(1, 0), #(2, 0), #(6, 1), #(6, 0)],
    state,
    fn(state, kill) {
      let #(spawn, ends) = kill
      let #(state, taken) = spawns.slay(state:, at_ms: 7000, spawn:)
      assert ends_told(taken, state, 1) == ends as int.to_string(spawn)
      assert ends_told(taken, state, 2) == ends as int.to_string(spawn)
      state
    },
  )
  Nil
}

/// Kel Voreth's doors, each as the object's number and the creature it is drawn from.
const doors = [#(101, 32_778), #(102, 32_779), #(103, 54_221), #(104, 34_155)]

/// The bosses' copy with the four doors beside them, started and with nobody in it.
fn doors_copy() -> State {
  bosses_copy_with(
    objects: list.map(doors, fn(door) {
      spawn_support.door(
        number: door.0,
        creature_id: door.1,
        place: spawns.at(int.to_float(door.0)),
      )
    }),
  )
}

/// Each door a step creates for a player: the door's creature, the unit id it is told
/// under and its stat 12, ordered by the creature. Fragment Zero's copy also holds Syrus,
/// Creature2 67931, an object with a checklist index and no door.
fn doors_created(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, Int, Result(Int, Nil))) {
  list.flat_map(spawns.sends(taken), fn(sent) {
    case sent.1 {
      map_message.Noticed(notice: map_message.ObjectsSeen(units:)) ->
        list.filter_map(units, fn(unit) {
          case unit.1 {
            static_object.CreatedWithChecklist(message)
              if message.creature_id == 67_931
            -> Error(Nil)
            created -> {
              let assert static_object.CreatedDoor(message) = created
                as "every other object of the copy is a door"
              Ok(#(
                message.creature_id,
                message.unit_id,
                unit_fields.stat(tail: message.tail, stat_id: 12),
              ))
            }
          }
        })
      _ -> []
    }
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// The creature and stat 12 of each door a step creates.
fn stands_created(
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(#(Int, Result(Int, Nil))) {
  list.map(doors_created(taken), fn(door) { #(door.0, door.2) })
}

/// The doors a step tells have changed: the connection, the door's creature and its stand.
fn door_changes(
  taken: QuietServiceStep(map_message.Outgoing),
  state: State,
  creatures: Dict(Int, Int),
) -> List(#(Int, Int, DoorStand)) {
  let connections: Dict(step.Address, Int) =
    dict.from_list(
      list.map([1, 2], fn(connection) {
        #(step.Unit(map_support.unit(state:, connection:)), connection)
      }),
    )
  list.filter_map(spawns.sends(taken), fn(sent) {
    case sent {
      #(
        to,
        map_message.Noticed(notice: map_message.DoorStands(unit_id:, stand:)),
      ) -> {
        let assert Ok(connection) = dict.get(connections, to)
          as "only a player that was shown the door is told of it"
        let assert Ok(creature) = dict.get(creatures, unit_id)
          as "a change names a door's unit"
        Ok(#(connection, creature, stand))
      }
      _ -> Error(Nil)
    }
  })
  |> list.sort(fn(first, second) {
    int.compare(first.1 * 10 + first.0, second.1 * 10 + second.0)
  })
}

pub fn a_door_opens_for_each_viewer_when_its_objective_succeeds_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, joined) =
    spawns.join(state: doors_copy(), at_ms: 6000, connection: 1, x: 95.0)
  let units =
    dict.from_list(
      list.map(doors_created(joined), fn(door) { #(door.1, door.0) }),
    )
  assert stands_created(joined)
    == [
      #(32_778, Ok(3)),
      #(32_779, Ok(3)),
      #(34_155, Ok(4)),
      #(54_221, Ok(3)),
    ]
    as "before the run every door but the walls is closed"
  let #(state, _) = spawns.ready(state:, at_ms: 6000, connection: 1)
  let #(state, _) = spawns.arrive(state:, at_ms: 6000, connection: 2, x: 95.0)
  // Connection 3 is out of sight of every door, so no change is told to it.
  let #(state, _) =
    spawns.join(state:, at_ms: 6000, connection: 3, x: spawns.far)

  // Drokk dies first: the pit does not count him, and 446 stays closed until 444 is done.
  let #(state, first) = spawns.slay(state:, at_ms: 7000, spawn: 1)
  let #(state, second) = spawns.slay(state:, at_ms: 7000, spawn: 2)
  let #(state, boss) = spawns.slay(state:, at_ms: 7000, spawn: 4)
  assert door_changes(first, state, units) == []
    && door_changes(second, state, units) == []
    && door_changes(boss, state, units) == []
    as "two of the pit's three kills and a boss's death open nothing"

  let #(state, pit) = spawns.slay(state:, at_ms: 7000, spawn: 6)
  assert door_changes(pit, state, units)
    == [#(1, 32_778, DoorOpen), #(2, 32_778, DoorOpen)]
    as "the Blood Pit's end opens Grond's gate alone"

  let #(state, grond) = spawns.slay(state:, at_ms: 7000, spawn: 3)
  assert door_changes(grond, state, units)
    == [
      #(1, 32_779, DoorOpen),
      #(2, 32_779, DoorOpen),
      #(1, 54_221, DoorOpen),
      #(2, 54_221, DoorOpen),
    ]
    as "Grond's death completes 444 and with it 446, whose creature died before"

  let #(state, again) = spawns.slay(state:, at_ms: 7000, spawn: 3)
  assert door_changes(again, state, units) == []
    as "a kill told twice changes no door"
}

pub fn a_player_who_meets_a_door_later_sees_it_as_it_stands_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, _) =
    spawns.arrive(state: doors_copy(), at_ms: 6000, connection: 1, x: 95.0)
  let #(state, _) =
    spawns.join(state:, at_ms: 6000, connection: 2, x: spawns.far)
  let #(state, _) = spawns.slay(state:, at_ms: 7000, spawn: 1)
  let #(state, _) = spawns.slay(state:, at_ms: 7000, spawn: 2)
  let #(state, _) = spawns.slay(state:, at_ms: 7000, spawn: 6)
  let after_the_pit = [
    #(32_778, Ok(4)),
    #(32_779, Ok(3)),
    #(34_155, Ok(4)),
    #(54_221, Ok(3)),
  ]

  let #(_, joined) = spawns.join(state:, at_ms: 8000, connection: 3, x: 95.0)
  assert stands_created(joined) == after_the_pit as "a player who joins"
  let #(_, moved) = spawns.move(state:, at_ms: 8000, connection: 2, x: 95.0)
  assert stands_created(moved) == after_the_pit as "a player who walks up"
  let #(away, _) =
    spawns.move(state:, at_ms: 8000, connection: 1, x: spawns.far)
  let #(_, back) = spawns.move(state: away, at_ms: 8500, connection: 1, x: 95.0)
  assert stands_created(back) == after_the_pit
    as "a player who goes out of sight and comes back"

  let #(state, _) = spawns.leave(state:, at_ms: 9000, connection: 1)
  let #(state, _) = spawns.leave(state:, at_ms: 9000, connection: 2)
  let #(_, again) =
    spawns.join(state:, at_ms: 9000 + reset_ms - 1, connection: 1, x: 95.0)
  assert stands_created(again) == after_the_pit
    as "a player who comes back before the empty copy resets"
  let #(_, fresh) =
    spawns.join(state:, at_ms: 9000 + reset_ms, connection: 1, x: 95.0)
  assert stands_created(fresh)
    == [
      #(32_778, Ok(3)),
      #(32_779, Ok(3)),
      #(34_155, Ok(4)),
      #(54_221, Ok(3)),
    ]
    as "a fresh copy's doors are closed again"
}

/// What the map answers the question `message`, asked at `at_ms`.
fn asked(
  state state: State,
  at_ms at_ms: Int,
  message message: map_message.Message,
) -> #(State, map_message.Outgoing) {
  let #(state, taken) =
    spawns.feed(
      state:,
      at_ms:,
      event: OwnEvent(Asked(caller: CallerId(99), message:)),
    )
  let assert [#(_, answer)] = connection_rule_support.replies(taken)
    as "the question is answered once"
  #(state, answer)
}

fn in_use(state: State, at_ms: Int) -> map_message.Outgoing {
  asked(state:, at_ms:, message: map_message.InUse(saved_at_unix_ms: None)).1
}

/// The question of a login whose save was made at `saved_at_ms` of the map's system clock.
fn login_finds(
  state: State,
  saved_at_ms saved_at_ms: Int,
  at_ms at_ms: Int,
) -> map_message.Outgoing {
  let message = map_message.InUse(saved_at_unix_ms: Some(saved_at_ms))
  asked(state:, at_ms:, message:).1
}

fn reset(state: State, at_ms: Int) -> #(State, map_message.Outgoing) {
  asked(
    state:,
    at_ms:,
    message: map_message.ResetCopy(unless_made_since_unix_ms: None),
  )
}

/// A join of player `connection` whose unit has not started yet, and the watch on its start.
fn starting(
  state state: State,
  at_ms at_ms: Int,
  connection connection: Int,
) -> #(State, step.WatchId) {
  let #(state, taken) =
    spawns.join_unstarted(
      state:,
      at_ms:,
      connection:,
      x: 95.0,
      alive: True,
      hidden: set.new(),
    )
  let assert Ok(#(watch, _)) = spawns.started_unit(taken)
    as "the join starts a unit"
  #(state, watch)
}

fn empty_copy() -> State {
  map_support.in_map(map: copy, spawns: [
    spawn_support.battle_beast(number: 1, x: 100.0),
  ])
}

pub fn a_copy_is_in_use_until_ten_minutes_after_its_last_player_test() -> Nil {
  use <- owned_test.run(30_000)
  let used = map_message.CopyUse(in_use: True)
  let unused = map_message.CopyUse(in_use: False)
  assert in_use(empty_copy(), 6000) == unused as "a copy nobody has entered"
  assert in_use(entered(map: copy), 7000) == used as "a player is inside"
  assert in_use(entered(map: copy), 6000 + reset_ms * 2) == used
    as "a player is inside, however long"
  let #(joining, _) = starting(state: empty_copy(), at_ms: 6000, connection: 1)
  assert in_use(joining, 7000) == used as "a player is still starting"
  let #(empty, _) =
    spawns.leave(state: entered(map: copy), at_ms: 10_000, connection: 1)
  assert in_use(empty, 10_000 + reset_ms - 1) == used
    as "1 ms short of ten minutes"
  assert in_use(empty, 10_000 + reset_ms) == unused as "ten minutes"
}

pub fn a_login_finds_a_copy_in_use_only_in_the_run_it_was_saved_in_test() -> Nil {
  use <- owned_test.run(30_000)
  let used = map_message.CopyUse(in_use: True)
  let unused = map_message.CopyUse(in_use: False)

  // The copy's map started at 5000 and player 1 has been inside since 6000.
  let inside = entered(map: copy)
  list.each(
    [
      #(
        "saved before the copy's map started: a lost map, or a later group with the same number after a server restart",
        4999,
        unused,
      ),
      #("saved as the copy's map started", 5000, unused),
      #("saved after the copy was made new, with a player inside", 5001, used),
    ],
    fn(row) {
      let #(why, saved_at_ms, answer) = row
      assert #(why, login_finds(inside, saved_at_ms:, at_ms: 7000))
        == #(why, answer)
    },
  )

  // Saved at 7000, inside; the last player goes at 10,000.
  let #(empty, _) = spawns.leave(state: inside, at_ms: 10_000, connection: 1)
  let at_ms = 10_000 + reset_ms - 1
  assert login_finds(empty, saved_at_ms: 7000, at_ms:) == used
    as "empty for less than ten minutes"
  let at_ms = 10_000 + reset_ms
  assert login_finds(empty, saved_at_ms: 7000, at_ms:) == unused
    as "empty for ten minutes"

  let #(back, _) = spawns.join(state: empty, at_ms:, connection: 2, x: 95.0)
  assert login_finds(back, saved_at_ms: 7000, at_ms: at_ms + 1) == unused
    as "ten minutes empty, then another player inside"
  assert login_finds(back, saved_at_ms: at_ms + 1, at_ms: at_ms + 2) == used
    as "saved in the run that began then"

  let #(fresh, _) = reset(empty, 11_000)
  let #(back, _) =
    spawns.join(state: fresh, at_ms: 12_000, connection: 2, x: 95.0)
  assert login_finds(back, saved_at_ms: 7000, at_ms: 13_000) == unused
    as "reset, then another player inside"

  let #(back, _) =
    spawns.join(state: empty, at_ms: 11_000, connection: 2, x: 95.0)
  assert login_finds(back, saved_at_ms: 7000, at_ms: 12_000) == used
    as "another player inside within ten minutes: the same run"
  let #(refused, _) = reset(back, 13_000)
  assert login_finds(refused, saved_at_ms: 7000, at_ms: 14_000) == used
    as "a reset refused makes nothing new"
}

pub fn a_join_still_starting_keeps_the_copy_from_a_reset_test() -> Nil {
  use <- owned_test.run(30_000)
  let done = map_message.CopyReset(reset: True)
  let kept = map_message.CopyReset(reset: False)
  let killed = kill(state: entered(map: copy), at_ms: 7000)
  let #(dead, _) = expire(state: killed, at_ms: 8000)
  let #(empty, _) = spawns.leave(state: dead, at_ms: 10_000, connection: 1)

  let #(fresh, answer) = reset(empty, 11_000)
  assert answer == done as "before the join: the empty copy is reset"
  let #(_, taken) =
    spawns.join(state: fresh, at_ms: 12_000, connection: 2, x: 95.0)
  assert started(taken) == [first] as "and the join finds the spawn alive"

  let #(joining, watch) = starting(state: empty, at_ms: 11_000, connection: 2)
  assert reset(joining, 11_001).1 == kept as "while the join is still starting"
  let #(inside, _) =
    spawns.feed(
      state: joining,
      at_ms: 11_002,
      event: OwnEvent(step.UnitStarted(watch:)),
    )
  assert reset(inside, 11_003).1 == kept as "after the join"
  let #(failed, _) =
    spawns.feed(
      state: joining,
      at_ms: 11_002,
      event: OwnEvent(UnitNotStarted(watch:, reason: "no memory")),
    )
  assert reset(failed, 11_003).1 == done as "after a start that failed"
}

pub fn a_reset_copy_starts_its_slain_spawns_and_its_event_again_test() -> Nil {
  use <- owned_test.run(30_000)
  let done = map_message.CopyReset(reset: True)
  let #(state, _) = spawns.slay(state: in_kel_voreth(), at_ms: 7000, spawn: 1)
  let #(state, _) = expire(state:, at_ms: 8000)
  let #(empty, _) = spawns.leave(state:, at_ms: 10_000, connection: 1)

  // One second after the copy emptied.
  let #(fresh, answer) = reset(empty, 11_000)
  assert answer == done
  let #(back, taken) =
    spawns.join(state: fresh, at_ms: 12_000, connection: 1, x: 95.0)
  assert list.contains(started(taken), first) as "the slain spawn lives again"
  let #(back, taken) = spawns.ready(state: back, at_ms: 12_000, connection: 1)
  assert news_of.noticed_to(taken, back, 1) == news_of.fresh_kel_voreth_join(0)
    as "and the run is a new one"

  // A second reset, after the copy emptied again.
  let #(empty_again, _) =
    spawns.leave(state: back, at_ms: 13_000, connection: 1)
  assert reset(empty_again, 14_000).1 == done

  // A run that has gone on with nothing slain is new after a reset too.
  let #(quiet, _) =
    spawns.leave(state: in_kel_voreth(), at_ms: 10_000, connection: 1)
  let #(fresh, answer) = reset(quiet, 11_000)
  assert answer == done
  assert told_on_arrival(state: fresh, at_ms: 100_000, connection: 1)
    == news_of.fresh_kel_voreth_join(0)
    as "the run starts again with the player who comes"
}

pub fn an_ordinary_death_told_after_a_reset_counts_in_no_run_test() -> Nil {
  use <- owned_test.run(30_000)
  let state = in_kel_voreth()
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  let #(empty, _) = spawns.leave(state:, at_ms: 9000, connection: 1)
  let #(fresh, _) = reset(empty, 9100)

  // It died of a damage over time before it took any word to retire, lay dead and ended.
  let #(state, _) = spawns.slain(state: fresh, at_ms: 9101, unit_id:, life:)
  let #(state, _) = spawns.expired(state:, at_ms: 9200, unit_id:, life:)
  let #(state, _) =
    spawns.creature_ended(state:, at_ms: 9200, watch: WatchId(life))

  let #(state, joined) =
    spawns.join(state:, at_ms: 12_000, connection: 1, x: 95.0)
  let #(state, told) = spawns.ready(state:, at_ms: 12_000, connection: 1)
  // The spawn starts again, and the Blood Pit's count is 0.
  assert #(
      list.contains(started(joined), first),
      news_of.noticed_to(told, state, 1),
    )
    == #(True, news_of.fresh_kel_voreth_join(0))
}

pub fn a_live_creature_is_retired_by_a_reset_and_its_next_life_counts_test() -> Nil {
  use <- owned_test.run(30_000)
  let state = in_kel_voreth()
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  let #(state, _) = spawns.leave(state:, at_ms: 9000, connection: 1)
  let #(state, taken) =
    spawns.feed(
      state:,
      at_ms: 9100,
      event: OwnEvent(Asked(
        caller: CallerId(99),
        message: map_message.ResetCopy(unless_made_since_unix_ms: None),
      )),
    )
  assert list.count(spawns.creatures_told(taken), fn(told) {
      told == #(unit_id, life, "Retire")
    })
    == 1
  let #(state, ended) =
    spawns.creature_ended(state:, at_ms: 9200, watch: WatchId(life))
  assert started(ended) == [] as "nobody sees it"

  let #(state, joined) =
    spawns.join(state:, at_ms: 12_000, connection: 1, x: 95.0)
  assert list.count(started(joined), fn(spawn) { spawn == first }) == 1
  let #(state, _) = spawns.ready(state:, at_ms: 12_000, connection: 1)
  let #(state, taken) = spawns.slay(state:, at_ms: 13_000, spawn: 1)
  assert news_of.noticed_to(taken, state, 1) == one_kill()
}

const infestation_copy = MapId(world_id: 1232, instance: 7)

const panel = 31

const boss = 41

const lumbering = 42

const breaches = [11, 12, 13, 14, 15, 16]

fn aboard(x: Float, z: Float) -> Place {
  place_support.in_infestation(x:, z:)
}

/// Where a player sees everything of the ship, in no goal's circle.
fn deck() -> Place {
  aboard(0.0, 60.0)
}

fn ship_object(number: Int, creature_id: Int, index: Int) -> StaticObject {
  StaticObject(
    ..spawn_support.holoring(number:, place: aboard(int.to_float(number), 80.0)),
    creature_id: Creature2Id(creature_id),
    faction_id: 219,
    base_faction_id: 219,
    checklist_index: index,
  )
}

fn ship_creature(number: Int, creature_id: Int, faction_id: Int) -> Spawn {
  Spawn(
    ..spawn_support.battle_beast(number:, x: 0.0),
    creature_id: Creature2Id(creature_id),
    faction_id:,
    base_faction_id: faction_id,
    place: aboard(int.to_float(number) -. 50.0, 80.0),
  )
}

/// A copy of Infestation with its goals' objects and creatures, started, nobody in it.
fn infestation_copy_state() -> State {
  let state =
    map_support.in_map_with_objects(
      map: infestation_copy,
      spawns: [
        ship_creature(panel, 22_662, 219),
        ship_creature(boss, 26_833, 845),
        ship_creature(lumbering, 22_669, 218),
      ],
      objects: list.flatten([
        list.index_map([1, 2, 3], fn(number, index) {
          ship_object(number, 22_493, index)
        }),
        list.index_map(breaches, fn(number, index) {
          ship_object(number, 36_844, index)
        }),
        [ship_object(21, 22_489, 0)],
      ]),
    )
  spawns.feed(state:, at_ms: 5000, event: OwnEvent(Started)).0
}

/// The connection's player enters the ship at `place` and is ready: the join's step and the
/// ready's.
fn boards(
  state: State,
  at_ms: Int,
  connection: Int,
  place: Place,
) -> #(
  State,
  QuietServiceStep(map_message.Outgoing),
  QuietServiceStep(map_message.Outgoing),
) {
  let #(state, joined) =
    spawns.join_hiding_at(
      state:,
      at_ms:,
      connection:,
      place:,
      alive: True,
      hidden: set.new(),
    )
  let #(state, readied) = spawns.ready(state:, at_ms:, connection:)
  #(state, joined, readied)
}

fn told_to_map(
  state: State,
  at_ms: Int,
  told: map_message.Told,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  spawns.feed(
    state:,
    at_ms:,
    event: OwnEvent(step.Told(message: map_message.Tells(told))),
  )
}

/// The use of the unit of `spawn` that the player of the address `from` finished.
fn use_told(
  state: State,
  from: unit_address.UnitAddress,
  spawn: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  told_to_map(state, 7000, map_message.UsedInCopy(from:, spawn: SpawnId(spawn)))
}

/// Player 1 uses each of these spawns: the state and the last use's step.
fn uses(
  state: State,
  used: List(Int),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let from = map_support.unit(state:, connection: 1)
  let assert [first, ..rest] = used
  list.fold(rest, use_told(state, from, first), fn(taken, spawn) {
    use_told(taken.0, from, spawn)
  })
}

/// The spawns of the static objects a step creates for the player `connection`.
fn objects_seen(
  taken: QuietServiceStep(map_message.Outgoing),
  state: State,
  connection: Int,
) -> List(Int) {
  object_units(taken, state, connection)
  |> list.map(fn(unit) { unit.0 })
  |> list.sort(int.compare)
}

/// What a step sends the player `connection`.
fn sent_to(
  taken: QuietServiceStep(map_message.Outgoing),
  state: State,
  connection: Int,
) -> List(map_message.Outgoing) {
  list.key_filter(
    spawns.sends(taken),
    step.Unit(map_support.unit(state:, connection:)),
  )
}

/// The spawn numbers a step starts a creature at.
fn starts_at(taken: QuietServiceStep(map_message.Outgoing)) -> List(Int) {
  list.filter_map(started(taken), fn(source) {
    case source {
      spawn_source.Stored(id: SpawnId(number)) -> Ok(number)
      _ -> Error(Nil)
    }
  })
  |> list.sort(int.compare)
}

/// The count of the goal `id` the player `connection` is told last in the step.
fn counted_of(
  taken: QuietServiceStep(map_message.Outgoing),
  state: State,
  connection: Int,
  id: Int,
) -> List(Int) {
  news_of.objectives_in(news_of.noticed_to(taken, state, connection))
  |> list.filter_map(fn(objective) {
    case objective.id.value == id {
      True -> Ok(objective.counted)
      False -> Error(Nil)
    }
  })
}

/// Player 1 aboard, in the circle of objective 1005, so the vents' goal is open.
fn at_the_vents() -> State {
  let #(state, _, _) = boards(infestation_copy_state(), 6000, 1, deck())
  spawns.move_to(state:, at_ms: 6500, connection: 1, place: aboard(-0.2, 87.6)).0
}

/// Player 1 with every goal up to the supplies' done, so the parasites' step is open: the
/// state and the step that opened it.
fn at_the_parasites() -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(state, _) = uses(at_the_vents(), [1, 2, 3, ..breaches])
  let #(state, _) =
    spawns.move_to(
      state:,
      at_ms: 6600,
      connection: 1,
      place: aboard(-34.5, 69.1),
    )
  uses(state, [21])
}

pub fn a_use_told_after_its_player_left_counts_test() -> Nil {
  use <- owned_test.run(30_000)
  let state = at_the_vents()
  let from = map_support.unit(state:, connection: 1)
  let #(state, _) = spawns.leave(state:, at_ms: 6800, connection: 1)
  // The vent's use, which the map takes after the leave.
  let #(state, _) = use_told(state, from, 1)
  // A unit of another run of the map, a spawn of no open goal or door and one of nothing.
  let earlier =
    unit_address.issue(
      map: infestation_copy,
      incarnation: 2,
      number: 1,
      rank: 1,
    )
  let #(state, _) = use_told(state, earlier, 2)
  let #(state, _) = use_told(state, from, boss)
  let #(state, _) = use_told(state, from, 999)
  let #(state, _, readied) = boards(state, 8000, 2, deck())
  assert counted_of(readied, state, 2, 228) == [1]
}

pub fn a_held_spawn_appears_when_its_goal_opens_test() -> Nil {
  use <- owned_test.run(30_000)
  // Before its goal a breach is not shown and the parasites are not started.
  let #(state, joined, _) = boards(infestation_copy_state(), 6000, 1, deck())
  assert objects_seen(joined, state, 1) == [1, 2, 3, 21]
  assert starts_at(joined) == [panel]
  let #(state, _, _) = boards(state, 6000, 2, aboard(spawns.far, 0.0))
  let #(state, _) =
    spawns.move_to(
      state:,
      at_ms: 6500,
      connection: 1,
      place: aboard(-0.2, 87.6),
    )
  // The breaches' goal opens: the player who sees them is sent them, the other is not.
  let #(state, opened) = uses(state, [1, 2, 3])
  assert objects_seen(opened, state, 1) == breaches
  assert objects_seen(opened, state, 2) == []
  // Out of sight and back after the goal closed: they are still there.
  let #(state, _) = uses(state, breaches)
  let #(state, _) =
    spawns.move_to(
      state:,
      at_ms: 6600,
      connection: 1,
      place: aboard(spawns.far, 0.0),
    )
  let #(state, back) =
    spawns.move_to(
      state:,
      at_ms: 6700,
      connection: 1,
      place: aboard(-34.5, 69.1),
    )
  assert list.filter(objects_seen(back, state, 1), list.contains(breaches, _))
    == breaches
  // The parasites start for those who see them when their step opens. The other player
  // comes to the Medical Bay too, whose goal needs everyone.
  let #(state, _) =
    spawns.move_to(
      state:,
      at_ms: 6800,
      connection: 2,
      place: aboard(-34.5, 69.1),
    )
  let #(state, opened) = uses(state, [21])
  assert starts_at(opened) == [boss, lumbering]
  // Slain, the boss counts and stays dead.
  let #(state, slain) = spawns.slay(state:, at_ms: 7000, spawn: boss)
  assert counted_of(slain, state, 1, 1500) == [1]
  let #(unit_id, life) = spawns.creature_of(state:, spawn: boss)
  let #(state, _) = spawns.expired(state:, at_ms: 8000, unit_id:, life:)
  let #(state, ended) =
    spawns.creature_ended(state:, at_ms: 8000, watch: WatchId(life))
  assert starts_at(ended) == []
  let #(state, _) =
    spawns.move_to(
      state:,
      at_ms: 9000,
      connection: 1,
      place: aboard(spawns.far, 0.0),
    )
  let #(_, back) =
    spawns.move_to(state:, at_ms: 9100, connection: 1, place: deck())
  assert !list.contains(starts_at(back), boss)
}

pub fn a_reset_retires_a_live_held_creature_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, opened) = at_the_parasites()
  assert starts_at(opened) == [boss, lumbering]
  let #(boss_unit, boss_life) = spawns.creature_of(state:, spawn: boss)
  let #(state, _) = spawns.leave(state:, at_ms: 9000, connection: 1)
  let #(state, taken) =
    spawns.feed(
      state:,
      at_ms: 9100,
      event: OwnEvent(Asked(
        caller: CallerId(99),
        message: map_message.ResetCopy(unless_made_since_unix_ms: None),
      )),
    )
  assert list.contains(spawns.creatures_told(taken), #(
    boss_unit,
    boss_life,
    "Retire",
  ))
    as "the live boss is retired"
  let #(state, ended) =
    spawns.creature_ended(state:, at_ms: 9200, watch: WatchId(boss_life))
  assert starts_at(ended) == []
  let #(_, joined, _) = boards(state, 9300, 1, deck())
  // The panel's creature has not ended, so only a parasite no longer held would start.
  assert starts_at(joined) == [] as "the boss is held again"
}

/// The dead creature's word on who hit it comes as late as its death does.
pub fn a_kill_shared_after_a_reset_pays_no_player_of_the_new_run_test() -> Nil {
  use <- owned_test.run(30_000)
  let state = in_kel_voreth()
  let #(unit_id, life) = spawns.creature_of(state:, spawn: 1)
  let shared = fn(state, at_ms) {
    let #(_, taken) =
      spawns.share_kill(
        state:,
        at_ms:,
        life:,
        credit: news_of.credit(unit_id:, creature_id: 24_039, faction_id: 874),
        hits: [],
        fights: False,
      )
    list.length(spawns.credits_sent(taken))
  }
  assert shared(state, 9000) == 1 as "in its own run the kill is owed"
  let #(state, _) = spawns.leave(state:, at_ms: 9000, connection: 1)
  let #(state, _) = reset(state, 9100)
  let #(state, _) = spawns.join(state:, at_ms: 9200, connection: 1, x: 95.0)
  let #(state, _) = spawns.ready(state:, at_ms: 9200, connection: 1)
  assert shared(state, 9300) == 0 as "the new run owes nothing for it"
}

pub fn a_death_told_after_a_reset_counts_in_no_run_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, _) = at_the_parasites()
  let #(boss_unit, boss_life) = spawns.creature_of(state:, spawn: boss)
  let #(_, lumbering_life) = spawns.creature_of(state:, spawn: lumbering)
  let #(state, _) = spawns.leave(state:, at_ms: 9000, connection: 1)
  let #(state, _) =
    spawns.feed(
      state:,
      at_ms: 9100,
      event: OwnEvent(Asked(
        caller: CallerId(99),
        message: map_message.ResetCopy(unless_made_since_unix_ms: None),
      )),
    )
  // The boss died of a damage over time before it took the reset's Retire.
  let #(state, _) =
    spawns.slain(state:, at_ms: 9101, unit_id: boss_unit, life: boss_life)
  let state =
    list.fold([boss_life, lumbering_life], state, fn(state, life) {
      spawns.creature_ended(state:, at_ms: 9200, watch: WatchId(life)).0
    })
  let #(state, _, _) = boards(state, 9300, 1, deck())
  let #(state, _) =
    spawns.move_to(
      state:,
      at_ms: 9400,
      connection: 1,
      place: aboard(-0.2, 87.6),
    )
  let #(state, _) = uses(state, [1, 2, 3, ..breaches])
  let #(state, _) =
    spawns.move_to(
      state:,
      at_ms: 9500,
      connection: 1,
      place: aboard(-34.5, 69.1),
    )
  let #(state, opened) = uses(state, [21])
  assert starts_at(opened) == [boss, lumbering]
    as "the new run starts its own boss"
  assert counted_of(opened, state, 1, 1500) == [0]
    as "and counts no death of the run before"
}

const fragment_zero_copy = MapId(world_id: 3180, instance: 7)

/// The props of the six airlock doors, the spawns 31 to 36.
const iris_doors = [
  #(31, 16_071_773_869_041),
  #(32, 16_316_587_004_913),
  #(33, 52_694_960_002_010),
  #(34, 52_798_039_217_114),
  #(35, 46_372_768_142_324),
  #(36, 46_269_688_927_220),
]

/// The spawns of the ten cargo crates.
const cargo_crates = [21, 22, 23, 24, 25, 26, 27, 28, 29, 30]

/// The spawns of the eight ambushers.
const ambushers = [1, 2, 3, 4, 5, 6, 7, 8]

/// The places of the run a player stands at, by their WorldLocation2 rows.
const start_48725 = #(9856.2, -5838.1)

const ambush_49225 = #(9894.7, -6032.5)

const lab_48716 = #(9400.1, -6081.3)

const garden_48726 = #(10_474.8, -6171.1)

const creche_48680 = #(9627.4, -6447.3)

const hall_48682 = #(9830.7, -6316.0)

const rest_48683 = #(9863.7, -5835.8)

fn in_wing(at: #(Float, Float)) -> Place {
  place_support.in_fragment_zero(x: at.0, z: at.1)
}

fn wing_creature(
  number: Int,
  creature_id: Int,
  faction_id: Int,
  at: #(Float, Float),
) -> Spawn {
  Spawn(
    ..ship_creature(number, creature_id, faction_id),
    place: in_wing(#(at.0 +. int.to_float(number % 8), at.1 +. 3.0)),
  )
}

/// A copy of Fragment Zero with its goals' creatures, objects and doors, started, nobody in
/// it, and a cargo crate at each of the spawns `crates`. Spawn 9, the boss of 4423, stands by
/// the start, so that it can be slain early.
fn fragment_zero_state(crates crates: List(Int)) -> State {
  fragment_zero_walking(crates:, walks: short_walks())
}

/// A walk that is over a moment after it starts, for each of the two walkers that steps wait
/// for.
fn short_walks() -> Dict(Creature2Id, spawn.Way) {
  let way =
    spawn.Way(run_speed: 7.0, legs: [
      spawn.Along([in_wing(hall_48682)]),
      spawn.Pause(100),
    ])
  dict.from_list([#(Creature2Id(68_886), way), #(Creature2Id(68_860), way)])
}

/// The events' timer that the step `taken` set fires, so a walk of `short_walks` is over.
fn walk_over(
  state: State,
  taken: QuietServiceStep(map_message.Outgoing),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let assert [#(timer, after_ms)] = spawns.timers(taken)
  spawns.feed(
    state:,
    at_ms: 7000 + after_ms,
    event: OwnEvent(ServiceTimerFired(timer: TimerId(timer))),
  )
}

/// The same with these walks for its walkers.
fn fragment_zero_walking(
  crates crates: List(Int),
  walks walks: Dict(Creature2Id, spawn.Way),
) -> State {
  let state =
    map_support.in_map_with_walks(
      walks:,
      map: fragment_zero_copy,
      spawns: list.flatten([
        list.map(ambushers, fn(number) {
          let creature_id = case number <= 4 {
            True -> 67_999
            False -> 68_000
          }
          wing_creature(number, creature_id, 248, ambush_49225)
        }),
        [
          wing_creature(9, 67_526, 248, start_48725),
          wing_creature(10, 67_527, 248, lab_48716),
          wing_creature(11, 67_528, 248, lab_48716),
          wing_creature(12, 67_966, 219, lab_48716),
          wing_creature(13, 69_088, 248, garden_48726),
          wing_creature(15, 67_522, 248, creche_48680),
          wing_creature(16, 67_961, 466, creche_48680),
          wing_creature(17, 68_886, 466, hall_48682),
          wing_creature(18, 68_854, 466, rest_48683),
          wing_creature(19, 67_991, 219, start_48725),
        ],
      ]),
      objects: [
        StaticObject(
          ..spawn_support.holoring(number: 14, place: in_wing(garden_48726)),
          creature_id: Creature2Id(67_931),
          faction_id: 219,
          base_faction_id: 219,
        ),
        ..list.append(
          list.map(crates, fn(number) {
            StaticObject(
              ..spawn_support.holoring(number:, place: in_wing(hall_48682)),
              unit_type: static_object.Collectible,
              creature_id: Creature2Id(67_965),
              faction_id: 219,
              base_faction_id: 219,
            )
          }),
          list.map(iris_doors, fn(door) {
            StaticObject(
              ..spawn_support.door(
                number: door.0,
                creature_id: 65_769,
                place: in_wing(hall_48682),
              ),
              world_object_id: door.1,
            )
          }),
        )
      ],
    )
  spawns.feed(state:, at_ms: 5000, event: OwnEvent(Started)).0
}

/// Player 1 moves to the place.
fn walks(
  state: State,
  at: #(Float, Float),
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  spawns.move_to(state:, at_ms: 6500, connection: 1, place: in_wing(at))
}

fn slays(state: State, slain: List(Int)) -> State {
  list.fold(slain, state, fn(state, spawn) {
    spawns.slay(state:, at_ms: 7000, spawn:).0
  })
}

/// The talk that the player of the unit `from` had with the creature of `spawn`.
fn talk_told(
  state: State,
  from: unit_address.UnitAddress,
  spawn: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing)) {
  let #(unit_id, _) = spawns.creature_of(state:, spawn:)
  told_to_map(
    state,
    7000,
    map_message.FromCharacter(map_message.TalkedInCopy(unit: from, unit_id:)),
  )
}

/// What player 1's walk from the start through 4446 did: the state after it, the step that
/// opened the ambush's goal, the step of the last ambusher's death, the step that opened the
/// lab's goal and the step that found Hugo.
type Walked {
  Walked(
    state: State,
    ambushed: QuietServiceStep(map_message.Outgoing),
    last_ambusher: QuietServiceStep(map_message.Outgoing),
    lab: QuietServiceStep(map_message.Outgoing),
    found: QuietServiceStep(map_message.Outgoing),
  )
}

/// The walk, with Hugo at the airlock and the first talk open.
fn walked_to_the_first_talk(crates crates: List(Int)) -> Walked {
  let walked = walked_to_the_first_talk_in(fragment_zero_state(crates:))
  let #(state, _) = walk_over(walked.state, walked.found)
  Walked(..walked, state:)
}

/// The same walk in this map.
fn walked_to_the_first_talk_in(state: State) -> Walked {
  let #(state, joined, readied) = boards(state, 6000, 1, in_wing(start_48725))
  assert list.filter(
      list.append(starts_at(joined), starts_at(readied)),
      list.contains([16, 17, 18, ..ambushers], _),
    )
    == [16]
    as "only the Hugo who is to be found stands before his goal"
  // The lab's first boss, slain before its step.
  let state = slays(state, [9])
  let #(state, _) = walks(state, #(9870.3, -5920.8))
  let #(state, ambushed) = walks(state, ambush_49225)
  let state = slays(state, list.take(ambushers, 7))
  let #(state, last_ambusher) = spawns.slay(state:, at_ms: 7000, spawn: 8)
  let #(state, _) = walks(state, #(9685.7, -6098.1))
  let #(state, lab) = walks(state, lab_48716)
  let state = slays(state, [10, 11])
  let #(state, _) = uses(state, [12])
  let #(state, _) = walks(state, #(9685.9, -6098.4))
  let #(state, _) = walks(state, #(10_121.3, -6117.8))
  let #(state, _) = walks(state, garden_48726)
  let state = slays(state, [13])
  let #(state, _) = uses(state, [14])
  let #(state, _) = walks(state, #(10_117.3, -6117.8))
  let #(state, _) = walks(state, #(9831.4, -6313.7))
  let #(state, _) = walks(state, creche_48680)
  let state = slays(state, [15])
  let #(state, found) = uses(state, [16])
  let #(state, _) = walks(state, hall_48682)
  Walked(state:, ambushed:, last_ambusher:, lab:, found:)
}

pub fn a_talk_told_after_its_player_left_counts_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = walked_to_the_first_talk(crates: []).state
  let from = map_support.unit(state:, connection: 1)
  let #(hugo, _) = spawns.creature_of(state:, spawn: 17)
  let #(state, _) = spawns.leave(state:, at_ms: 6800, connection: 1)
  // A unit of another run of the map talks: nothing counts.
  let earlier =
    unit_address.issue(
      map: fragment_zero_copy,
      incarnation: 2,
      number: 1,
      rank: 1,
    )
  let #(state, _) =
    told_to_map(
      state,
      7000,
      map_message.FromCharacter(map_message.TalkedInCopy(
        unit: earlier,
        unit_id: hugo,
      )),
    )
  let #(state, _, readied) = boards(state, 8000, 2, in_wing(hall_48682))
  assert counted_of(readied, state, 2, 4641) == [0]
  // The talk the map takes after the leave of the player who had it.
  let #(state, taken) =
    told_to_map(
      state,
      8500,
      map_message.FromCharacter(map_message.TalkedInCopy(
        unit: from,
        unit_id: hugo,
      )),
    )
  assert counted_of(taken, state, 2, 4641) == [1]
}

pub fn held_creatures_appear_with_their_goals_and_a_reset_copy_has_its_doors_shut_test() -> Nil {
  use <- owned_test.run(60_000)
  let walked = walked_to_the_first_talk(crates: [])
  assert starts_at(walked.ambushed) == ambushers
  assert counted_of(walked.last_ambusher, walked.state, 1, 4425) == [8]
  assert counted_of(walked.lab, walked.state, 1, 4423) == [1]
    as "the boss slain early counts when its step opens"
  assert list.contains(starts_at(walked.found), 17)
  assert !list.contains(starts_at(walked.found), 18)

  let state = walked.state
  let from = map_support.unit(state:, connection: 1)
  let #(state, talked) = talk_told(state, from, 17)
  assert !list.contains(starts_at(talked), 18)
  let #(state, led_back) = walk_over(state, talked)
  assert list.contains(starts_at(led_back), 18)
  let #(state, _) = walks(state, rest_48683)
  let #(state, last) = talk_told(state, from, 18)
  assert counted_of(last, state, 1, 4642) == [1]

  // A player that comes now finds every door open. Both leave, the copy is reset, and one
  // put back inside, as a house pad puts it, finds them shut.
  let #(state, joined, _) = boards(state, 8000, 2, in_wing(hall_48682))
  assert stands_created(joined) == list.repeat(#(65_769, Ok(4)), 6)
  let #(state, _) = spawns.leave(state:, at_ms: 9000, connection: 1)
  let #(state, _) = spawns.leave(state:, at_ms: 9000, connection: 2)
  let #(state, _) =
    spawns.feed(
      state:,
      at_ms: 9100,
      event: OwnEvent(Asked(
        caller: CallerId(99),
        message: map_message.ResetCopy(unless_made_since_unix_ms: None),
      )),
    )
  let #(_, joined, _) = boards(state, 9300, 1, in_wing(hall_48682))
  assert stands_created(joined) == list.repeat(#(65_769, Ok(3)), 6)
}

/// The unit ids of the static objects a step creates for the player `connection`, by spawn.
fn object_units(
  taken: QuietServiceStep(map_message.Outgoing),
  state: State,
  connection: Int,
) -> List(#(Int, Int)) {
  sent_to(taken, state, connection)
  |> list.flat_map(fn(message) {
    case message {
      map_message.Noticed(notice: map_message.ObjectsSeen(units:)) ->
        list.map(units, fn(unit) {
          let SpawnId(number) = unit.0
          #(number, static_object.unit_id(created: unit.1))
        })
      _ -> []
    }
  })
}

/// The unit ids a step tells the player `connection` it no longer sees.
fn unseen_by(
  taken: QuietServiceStep(map_message.Outgoing),
  state: State,
  connection: Int,
) -> List(Int) {
  sent_to(taken, state, connection)
  |> list.flat_map(fn(message) {
    case message {
      map_message.Noticed(notice: map_message.ObjectsUnseen(unit_ids:)) ->
        unit_ids
      _ -> []
    }
  })
}

pub fn a_counted_crate_leaves_every_players_sight_until_a_new_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = walked_to_the_first_talk(crates: cargo_crates).state
  let from = map_support.unit(state:, connection: 1)
  let #(state, joined, readied) = boards(state, 8000, 2, in_wing(hall_48682))
  let shown =
    list.append(object_units(joined, state, 2), object_units(readied, state, 2))
  let assert Ok(second_crate) = list.key_find(shown, 21)

  let #(state, taken) = use_told(state, from, 21)
  assert counted_of(taken, state, 2, 4431) == [1]
  assert unseen_by(taken, state, 2) == [second_crate]
  assert list.length(unseen_by(taken, state, 1)) == 1
    as "the player who used it no longer sees it"

  // The event ends, and the crate stays out of sight; the next one stands.
  let #(state, _) = spawns.leave(state:, at_ms: 9000, connection: 2)
  let #(state, talked) = talk_told(state, from, 17)
  let #(state, _) = walk_over(state, talked)
  let #(state, _) = walks(state, rest_48683)
  let #(state, last) = talk_told(state, from, 18)
  assert counted_of(last, state, 1, 4642) == [1]
  let #(state, joined, readied) = boards(state, 9100, 2, in_wing(hall_48682))
  let seen =
    list.append(objects_seen(joined, state, 2), objects_seen(readied, state, 2))
  assert !list.contains(seen, 21)
  assert list.contains(seen, 22)

  // A new copy has it again.
  let #(state, _) = spawns.leave(state:, at_ms: 9200, connection: 1)
  let #(state, _) = spawns.leave(state:, at_ms: 9200, connection: 2)
  let #(state, _) =
    spawns.feed(
      state:,
      at_ms: 9300,
      event: OwnEvent(Asked(
        caller: CallerId(99),
        message: map_message.ResetCopy(unless_made_since_unix_ms: None),
      )),
    )
  let #(state, joined, readied) = boards(state, 9400, 1, in_wing(hall_48682))
  let seen =
    list.append(objects_seen(joined, state, 1), objects_seen(readied, state, 1))
  assert list.contains(seen, 21)
}

/// Where Captain Hugo of spawn 17 stands before he walks.
const hugo_at = #(9831.7, -6313.0)

/// A way long enough that he is still on it minutes later: 700 units, the pause, then 700
/// more.
fn long_way() -> Dict(Creature2Id, spawn.Way) {
  let along = fn(from: Float, to: Float) {
    spawn.Along([
      in_wing(#(from, hugo_at.1)),
      in_wing(#(to, hugo_at.1)),
    ])
  }
  dict.from_list([
    #(
      Creature2Id(68_886),
      spawn.Way(run_speed: 7.0, legs: [
        along(hugo_at.0, hugo_at.0 +. 700.0),
        spawn.Pause(5000),
        along(hugo_at.0 +. 700.0, hugo_at.0 +. 1400.0),
      ]),
    ),
  ])
}

/// The creature the step starts at spawn 17, started as the shell starts it and told what
/// the step sends it: its rule's place and news for its first viewer's first create, and the
/// path the map sent it.
fn first_create(
  taken: QuietServiceStep(map_message.Outgoing),
  at_ms: Int,
) -> #(List(unit_news.News), creature_path.Path) {
  let assert [start] =
    list.filter_map(spawns.starts(taken), fn(start) {
      case { start.1 }.spawn {
        spawn_source.Stored(id: SpawnId(17)) -> Ok(start.1)
        _ -> Error(Nil)
      }
    })
    as "the step starts Hugo"
  assert start.viewers == [] as "he is told of no viewer before his path"
  let told =
    list.filter_map(spawns.sends(taken), fn(sent) {
      case sent.0 {
        step.Creature(unit_id:, ..) if unit_id == start.unit_id -> Ok(sent.1)
        _ -> Error(Nil)
      }
    })
  let assert [map_message.Walk(path:), map_message.Seen(..)] = told
    as "his path, then who sees him"
  let hugo =
    creature.new(creature.Settings(
      creature: start,
      spawn: wing_creature(17, 68_886, 466, hall_48682),
      kind: spawns.default_kinds().default,
      numbers: spawn_support.numbers,
      route: None,
      ground: None,
    ))
  let feed = fn(state, event) {
    creature.step(state, connection_rule_support.input_at_ms(ms: at_ms, event:))
  }
  let #(hugo, _) = feed(hugo, OwnEvent(Started))
  let #(_, news) =
    list.fold(told, #(hugo, []), fn(run, message) {
      let assert Ok(message) = creature.told_by_map(message)
      let #(state, taken) = feed(run.0, OwnEvent(step.Told(message)))
      let news =
        creature_news_support.relayed_to(taken:, connection: ConnectionId(1))
        |> list.filter_map(fn(delivered) {
          case delivered {
            map_message.News(news:) -> Ok(news.news)
            map_message.Tell(..)
            | map_message.Landed(..)
            | map_message.Said(..) -> Error(Nil)
          }
        })
      #(state, list.append(run.1, news))
    })
  #(news, path)
}

/// Whether the first create puts Hugo `units` along his way, started at 7 s, and sends the
/// rest of it.
fn shows_him_at(
  taken: QuietServiceStep(map_message.Outgoing),
  at_ms: Int,
  units: Float,
) -> Nil {
  let #(news, path) = first_create(taken, at_ms)
  let to = in_wing(#(hugo_at.0 +. 700.0, hugo_at.1))
  assert path
    == creature_path.Running(
      from: in_wing(hugo_at),
      via: [],
      to:,
      started_ms: 7000,
      speed: 7.0,
    )
  let assert [CreatureAppeared(place:, ..), CreatureMoved(path: rest), ..] =
    news
    as "he appears, then walks on"
  let here = in_wing(#(hugo_at.0 +. units, hugo_at.1))
  assert creature_path.distance(place, here) <. 0.1
  assert rest == creature_path.rest_of(path:, now_ms: at_ms)
}

pub fn a_creature_that_starts_mid_walk_is_told_the_rest_test() -> Nil {
  use <- owned_test.run(60_000)
  // He sets out at 7 s, with the talk that finds him.
  let state =
    walked_to_the_first_talk_in(fragment_zero_walking(
      crates: [],
      walks: long_way(),
    )).state

  // His creature crashes, and the map starts it again a minute later.
  let #(_, life) = spawns.creature_of(state:, spawn: 17)
  let #(waiting, crashed) =
    spawns.creature_ended(state:, at_ms: 8000, watch: WatchId(life))
  let assert [#(timer, after_ms)] = spawns.timers(crashed)
  let at_ms = 8000 + after_ms
  let #(again, restarted) =
    spawns.feed(
      state: waiting,
      at_ms:,
      event: OwnEvent(ServiceTimerFired(timer: TimerId(timer))),
    )
  // 61 s at 7 units a second.
  shows_him_at(restarted, at_ms, 427.0)
  // With his viewers, he is not retired as unseen.
  let #(_, swept) = spawns.sweep(state: again, at_ms: at_ms + 120_000)
  assert list.all(spawns.creature_sends(swept), fn(sent) { sent.1 != "Retire" })

  // No player sees him, the idle stop ends him, and one comes back.
  let #(away, _) =
    spawns.move_to(
      state:,
      at_ms: 8000,
      connection: 1,
      place: in_wing(#(20_000.0, 20_000.0)),
    )
  let #(retiring, _) = spawns.sweep(state: away, at_ms: 80_000)
  let #(ended, _) =
    spawns.creature_ended(state: retiring, at_ms: 80_010, watch: WatchId(life))
  let #(_, back) =
    spawns.move_to(
      state: ended,
      at_ms: 81_000,
      connection: 1,
      place: in_wing(hall_48682),
    )
  // 74 s at 7 units a second.
  shows_him_at(back, 81_000, 518.0)
}

pub fn a_walker_is_in_sight_along_its_whole_way_test() -> Nil {
  use <- owned_test.run(30_000)
  let way =
    dict.from_list([
      #(
        Creature2Id(68_886),
        spawn.Way(run_speed: 7.0, legs: [
          spawn.Along([spawns.at(100.0), spawns.at(3000.0)]),
          spawn.Pause(5000),
          spawn.Along([spawns.at(3000.0), spawns.at(5000.0)]),
        ]),
      ),
    ])
  let walker =
    Spawn(
      ..spawn_support.battle_beast(number: 1, x: 100.0),
      creature_id: Creature2Id(68_886),
    )
  let standing = spawn_support.battle_beast(number: 2, x: 110.0)
  let state =
    map_support.in_map_with_walks(
      map: open_world,
      spawns: [walker, standing],
      objects: [],
      walks: way,
    )
  let #(state, _) = spawns.feed(state:, at_ms: 5000, event: OwnEvent(Started))
  // Each row: where the player enters, and the spawns it then sees.
  [#(100.0, [1, 2]), #(3000.0, [1]), #(5500.0, [1]), #(7000.0, [])]
  |> list.each(fn(row) {
    let #(x, seen) = row
    let #(_, joined) = spawns.join(state:, at_ms: 6000, connection: 1, x:)
    assert #(x, list.sort(starts_at(joined), int.compare)) == #(x, seen)
  })
}

/// What the step tells the live creature of spawn 19.
fn told_to_19(
  state: State,
  taken: QuietServiceStep(map_message.Outgoing),
) -> List(map_message.Outgoing) {
  let #(unit, _) = spawns.creature_of(state:, spawn: 19)
  list.filter_map(spawns.sends(taken), fn(sent) {
    case sent.0 {
      step.Creature(unit_id:, ..) if unit_id == unit -> Ok(sent.1)
      _ -> Error(Nil)
    }
  })
}

/// The events' timer, as the step set it, fired: the state, the step and the time.
fn fires(
  state: State,
  taken: QuietServiceStep(map_message.Outgoing),
  now_ms: Int,
) -> #(State, QuietServiceStep(map_message.Outgoing), Int) {
  let assert [#(timer, after_ms)] = spawns.timers(taken)
  let at_ms = now_ms + after_ms
  let #(state, taken) =
    spawns.feed(
      state:,
      at_ms:,
      event: OwnEvent(ServiceTimerFired(timer: TimerId(timer))),
    )
  #(state, taken, at_ms)
}

pub fn a_live_walker_is_told_each_change_and_starts_again_on_a_new_copy_test() -> Nil {
  use <- owned_test.run(60_000)
  let along = fn(from: Float, to: Float) {
    spawn.Along([in_wing(#(from, -5900.0)), in_wing(#(to, -5900.0))])
  }
  let run = fn(from: Float, to: Float, started_ms: Int) {
    creature_path.Running(
      from: in_wing(#(from, -5900.0)),
      via: [],
      to: in_wing(#(to, -5900.0)),
      started_ms:,
      speed: 7.0,
    )
  }
  let state =
    fragment_zero_walking(
      crates: [],
      walks: dict.from_list([
        #(
          Creature2Id(67_991),
          spawn.Way(run_speed: 7.0, legs: [
            along(9000.0, 9700.0),
            spawn.Pause(5000),
            along(9700.0, 10_400.0),
          ]),
        ),
      ]),
    )
  let #(state, joined, readied) = boards(state, 6000, 1, in_wing(start_48725))
  assert list.contains(list.append(starts_at(joined), starts_at(readied)), 19)
  let #(_, life) = spawns.creature_of(state:, spawn: 19)
  // The ambush's goal opens: he runs 100 s, stands 5 s and runs on.
  let #(state, taken) = walks(state, #(9870.3, -5920.8))
  assert told_to_19(state, taken)
    == [map_message.Walk(run(9000.0, 9700.0, 6500))]
  let #(state, taken, now_ms) = fires(state, taken, 6500)
  assert now_ms == 106_500
  assert told_to_19(state, taken)
    == [map_message.Walk(creature_path.Standing(in_wing(#(9700.0, -5900.0))))]
  let #(state, taken, now_ms) = fires(state, taken, now_ms)
  assert now_ms == 111_500
  assert told_to_19(state, taken)
    == [map_message.Walk(run(9700.0, 10_400.0, 111_500))]
  // The empty copy made new ends him, and he starts again where he is stored.
  let #(state, _) = spawns.leave(state:, at_ms: 112_000, connection: 1)
  let #(state, reset) =
    spawns.feed(
      state:,
      at_ms: 112_100,
      event: OwnEvent(Asked(
        caller: CallerId(99),
        message: map_message.ResetCopy(unless_made_since_unix_ms: None),
      )),
    )
  // The reset retires every live creature, so his one word is picked out by his unit.
  let #(walker, _) = spawns.creature_of(state:, spawn: 19)
  let told =
    list.filter(spawns.creature_sends(reset), fn(sent) {
      sent.1 == "Retire" || sent.1 == "Walk"
    })
  assert list.all(told, fn(sent) { sent.1 == "Retire" })
    as "nobody is told a walk"
  assert list.count(told, fn(sent) { sent.0 == walker }) == 1
  assert list.unique(told) == told as "nobody is retired twice"
  let #(state, _) =
    spawns.creature_ended(state:, at_ms: 112_200, watch: WatchId(life))
  let #(_, joined, readied) = boards(state, 113_000, 1, in_wing(start_48725))
  let first_viewers =
    list.append(spawns.starts(joined), spawns.starts(readied))
    |> list.filter_map(fn(start) {
      case { start.1 }.spawn {
        spawn_source.Stored(id: SpawnId(19)) ->
          Ok(list.length({ start.1 }.viewers))
        _ -> Error(Nil)
      }
    })
  assert first_viewers == [1] as "started with its viewer, so on no walk"
}

pub fn a_replaced_hugo_is_unseen_by_each_who_saw_him_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = walked_to_the_first_talk(crates: []).state
  let from = map_support.unit(state:, connection: 1)
  let #(hugo, _) = spawns.creature_of(state:, spawn: 17)
  let #(state, talked) = talk_told(state, from, 17)
  assert list.contains(spawns.creature_sends(talked), #(hugo, "Retire"))
  let unseen =
    list.filter(sent_to(talked, state, 1), fn(message) {
      case message {
        map_message.Noticed(notice: map_message.UnitUnseen(unit_id:, ..)) ->
          unit_id == hugo
        _ -> False
      }
    })
  assert list.length(unseen) == 1
    as "player 1 is told that the Hugo of the way out has left its sight"
}

/// The answer of a player whom one blow of a strike reached.
fn a_blow() -> strike_tell.Outcome {
  strike_tell.Landed(
    descriptions: [
      hit.Description(
        spell4_effects_id: 1,
        delay_ms: 0,
        damage: cast_support.landed_damage(
          amount: 21,
          killed: 0,
          combat_result: combat_result.Hit,
          damage_type: damage_type.Physical,
        ),
      ),
    ],
    controls: [],
    armor_removed: 0,
    gates_passed: [],
    stack: None,
  )
}

/// Player 1 tells the creature `striker`, by its unit and life, how the strike of
/// `spell4_id` went on it.
fn answers(
  state state: State,
  at_ms at_ms: Int,
  striker striker: #(Int, Int),
  spell4_id spell4_id: Int,
  outcome outcome: strike_tell.Outcome,
) -> State {
  let #(unit_id, life) = striker
  spawns.tell_creature(
    state:,
    at_ms:,
    from: map_support.unit(state:, connection: 1),
    unit_id:,
    life:,
    payload: map_message.StrikeAnswered(
      answered: strike_tell.Answered(
        key: strike_tell.Key(
          cast_id: 1,
          occasion: strike_tell.AtGo(phase: 0),
          unit_id: 1,
        ),
        outcome:,
      ),
      spell4_id: Spell4Id(spell4_id),
    ),
  ).0
}

/// How goal 976 stands as player 1 is told it while the Blood Pit, Grond and Drokk die:
/// Kel Voreth's "The Sky Is Falling", lost to any "Homing Barrage" (Spell4 39342).
fn sky_told(
  state: State,
  at_ms: Int,
) -> List(public_event_objective_status.PublicEventObjectiveStatus) {
  let #(_, told) =
    list.fold([1, 2, 6, 3, 4], #(state, []), fn(taken, spawn) {
      let #(state, step) = spawns.slay(state: taken.0, at_ms:, spawn:)
      #(state, list.append(taken.1, news_of.noticed_to(step, state, 1)))
    })
  list.filter_map(told, fn(item) {
    case item {
      ObjectiveChanged(objective:) if objective.id.value == 976 ->
        Ok(objective.status)
      _ -> Error(Nil)
    }
  })
}

pub fn a_landed_strike_is_told_to_the_run_and_a_missed_one_is_not_test() -> Nil {
  use <- owned_test.run(30_000)
  let state = in_kel_voreth()
  // Drokk is spawn 4.
  let drokk = spawns.creature_of(state:, spawn: 4)
  list.each(
    [
      #("a blow of Homing Barrage", 39_342, a_blow(), Failed),
      #("a deflected one", 39_342, strike_tell.Deflected([]), Succeeded),
      #(
        "one that found the player dead",
        39_342,
        strike_tell.Refused(strike_tell.Dead),
        Succeeded,
      ),
      #(
        "one with no blow",
        39_342,
        strike_tell.Landed([], [], 0, [], None),
        Succeeded,
      ),
      #("a blow of his Bash", 39_183, a_blow(), Succeeded),
    ],
    fn(row) {
      let #(reason, spell4_id, outcome, status) = row
      let state =
        answers(state:, at_ms: 6500, striker: drokk, spell4_id:, outcome:)
      assert sky_told(state, 7000) == [status] as reason
    },
  )

  // Told after the copy was made new, it counts in no run.
  let #(state, _) = spawns.leave(state:, at_ms: 10_000, connection: 1)
  let #(state, _) =
    spawns.feed(
      state:,
      at_ms: 10_100,
      event: OwnEvent(Asked(
        caller: CallerId(99),
        message: map_message.ResetCopy(unless_made_since_unix_ms: None),
      )),
    )
  let state =
    list.fold([1, 2, 3, 4, 5, 6], state, fn(state, spawn) {
      let #(_, life) = spawns.creature_of(state:, spawn:)
      spawns.creature_ended(state:, at_ms: 10_200, watch: WatchId(life)).0
    })
  let #(state, _) = spawns.arrive(state:, at_ms: 11_000, connection: 1, x: 95.0)
  assert spawns.creature_of(state:, spawn: 4) != drokk as "a new Drokk"
  let state =
    answers(
      state:,
      at_ms: 11_100,
      striker: drokk,
      spell4_id: 39_342,
      outcome: a_blow(),
    )
  assert sky_told(state, 11_200) == [Succeeded]
}
