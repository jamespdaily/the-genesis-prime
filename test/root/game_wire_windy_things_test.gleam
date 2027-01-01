//// "Windy Things" on the whole server, over real sockets, a real database and the content
//// load: the eight kills, six rides of the dust devils and the hand-in over the communicator.
//// Expected values come from these places.
//// - Quest2 7652 (level 45, flags 8, so handed in over the communicator): QuestObjective
////   13935, 8 kills of TargetGroup 8867 (Creature2 35955 among them), and 13938, 6 rides
////   of the dust devils.
//// - Creature2 43050, Whirlygig: `questIdReceive02` is 7652, so the player hands the quest in
////   and the server does not complete it by itself.
//// - Creature2 36581, the Tanglewind Dust Devil, and Spell4 39913, its throw:
////   `Spell4Effects` 90480 adds 1 to goal 1 of the quest for a thrown player in WorldZone
////   1936.
//// - The world database's spawn rows 36250 and 36260: where two dust devils stand.
//// - Quest state 2 is Achieved and 3 Completed.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/float
import gleam/int
import gleam/list
import support/driven_time
import support/game_wire_support
import support/login_support
import support/played_wire_support.{
  type Play, handed_in, killed, moved, progress_of, told_state,
}
import tools/owned_test
import unitest

const exile = 167

const dominion = 166

const windy_things = 7652

const dust_devil = 36_581

const kill_creature = 35_955

/// Where the world database stands two dust devils (its spawns 36250 and 36260).
const devils = [
  #(2016.286, -680.1362, 3181.292),
  #(2026.269, -680.5833, 3175.767),
]

/// A spot as far from the one dust devil as from the other, over 11 m.
const between = #(2016.4, -680.3, 3169.8)

/// A spot 30 m further from both. The ways from the kills to it and from it to `between` pass
/// each dust devil at over 11 m.
const beside = #(2001.8, -680.3, 3143.6)

/// Where the test stands the eight creatures of the kill goal, 40 m apart.
fn kill_stands() -> List(#(Float, Float, Float)) {
  list.map([0, 1, 2, 3, 4, 5, 6, 7], fn(k) {
    #(1900.0, -680.0, 3000.0 +. 40.0 *. int.to_float(k))
  })
}

// Whole server: the kills, the throws on the move, the character's count and the hand-in cross the unit, the map, the character and the store
pub fn windy_things_is_finished_by_six_rides_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  finished_by_rides(tables:, side: "Exile", name: "Wind Rider", faction: exile)
}

// Whole server: the same path for the other side, on its own server so that each test starts one
pub fn windy_things_is_finished_by_six_rides_for_the_dominion_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  finished_by_rides(
    tables:,
    side: "Dominion",
    name: "Gust Rider",
    faction: dominion,
  )
}

fn finished_by_rides(
  tables tables: table_store.Tables,
  side side: String,
  name name: String,
  faction faction: Int,
) -> Nil {
  let #(play, started) = entered(tables:, name:, faction:, held: [windy_things])

  let #(play, kills) =
    list.index_fold(kill_stands(), #(play, []), fn(done, at, index) {
      let #(play, frames) = done
      let clock = 1000 * { index + 2 }
      let #(play, _) = moved(play, #(at.0, at.1, at.2 +. 12.0), clock)
      let #(play, fought) = killed(play, kill_creature, at, clock + 500)
      #(play, list.append(frames, fought))
    })
  assert progress_of(kills, windy_things) == list.repeat(0, 8)
    as { side <> ": each of the eight kills counts" }

  let #(play, rides) = ridden_six_times(play)
  assert list.length(throws_of(rides)) == 6
    as { side <> ": each of the six steps throws" }
  assert progress_of(rides, windy_things) == list.repeat(1, 6)
    as { side <> ": each ride counts goal 13938" }
  assert told_state(rides, windy_things, 2)
    as { side <> ": the sixth ride makes the quest Achieved" }
  let play = handed_in(play, windy_things)
  game_client.close(play.game)
  login_support.stop(started)
}

// Whole server: the throw on the move and the character's count, which stays still without the quest
pub fn a_rider_without_the_quest_is_thrown_and_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let #(play, started) =
    entered(tables:, name: "Idle Rider", faction: exile, held: [])
  let #(play, rides) = ridden_six_times(play)
  assert list.length(throws_of(rides)) == 6
    as "a player without the quest is thrown all the same"
  assert progress_of(rides, windy_things) == [] as "and nothing counts"
  game_client.close(play.game)
  login_support.stop(started)
}

/// A player in WorldZone 1936 of the side, on a server that holds the two dust devils and
/// the eight creatures of the kill goal.
fn entered(
  tables tables: table_store.Tables,
  name name: String,
  faction faction: Int,
  held held: List(Int),
) -> #(Play, login_support.Started) {
  played_wire_support.entered(
    tables:,
    setup: played_wire_support.Setup(
      name:,
      faction:,
      level: 45,
      held:,
      completed: [],
      world_id: 1061,
      world_zone_id: 1936,
      position: beside,
      places: [],
      stands: stands(),
    ),
  )
}

/// The statements that stand the two dust devils and the eight creatures.
fn stands() -> List(String) {
  list.append(
    list.map(devils, fn(at) { #(dust_devil, 23_813, 219, at) }),
    list.map(kill_stands(), fn(at) { #(kill_creature, 24_676, 1238, at) }),
  )
  |> list.map(fn(stand) {
    let #(creature, display, faction, at) = stand
    "insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values ('server_choice', 0, "
    <> int.to_string(creature)
    <> ", 1061, 1936, "
    <> coordinates(at)
    <> ", 0, 0, 0, "
    <> int.to_string(display)
    <> ", 0, "
    <> int.to_string(faction)
    <> ", "
    <> int.to_string(faction)
    <> ", 0, 0)"
  })
}

fn coordinates(at: #(Float, Float, Float)) -> String {
  float.to_string(at.0)
  <> ", "
  <> float.to_string(at.1)
  <> ", "
  <> float.to_string(at.2)
}

/// The player to between the dust devils, then onto one and back six times, the two in turn,
/// 3 s between two throws: what the server wrote for the six rides.
fn ridden_six_times(play: Play) -> #(Play, List(Frame)) {
  let #(play, _) = moved(play, beside, 20_000)
  let #(play, _) = moved(play, between, 21_000)
  let assert [first, second] = devils
  [first, second, first, second, first, second]
  |> list.index_fold(#(play, []), fn(done, devil, index) {
    let #(play, frames) = done
    let clock = 22_000 + index * 4000
    let #(play, on) = moved(play, devil, clock)
    driven_time.advance(time: play.time, ms: 3000)
    let #(play, off) = moved(play, between, clock + 2000)
    #(play, list.flatten([frames, on, off]))
  })
}

/// The casts of the dust devil's throw among the frames: one player is on the server, so
/// each is a throw of that player.
fn throws_of(frames: List(Frame)) -> List(#(Int, Int)) {
  game_client.starts_of(
    events: game_client.casts_in(frames:),
    spell4_id: 39_913,
  )
}
