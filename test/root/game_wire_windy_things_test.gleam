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

import bots/bot_frames
import bots/game_client
import genesis_prime
import genesis_prime/data/message/spell_started
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/float
import gleam/int
import gleam/list
import support/content_support
import support/driven_time
import support/game_wire_support
import support/login_support
import support/played_quest_support.{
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

/// A spot between the two dust devils, over 5 m from each.
const between = #(2021.3, -680.3, 3178.5)

/// A spot beside them that a move from the kills to `between` passes, clear of both.
const beside = #(2021.3, -680.3, 3150.0)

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
  // #(side, character, faction)
  [#("Exile", "Wind Rider", exile), #("Dominion", "Gust Rider", dominion)]
  |> list.each(finished_by_rides(_, tables))
  rides_without_the_quest(tables)
}

fn finished_by_rides(
  side: #(String, String, Int),
  tables: table_store.Tables,
) -> Nil {
  let #(side, name, faction) = side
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
  assert list.length(throws_of(rides, play.player)) == 6
    as { side <> ": each of the six steps throws" }
  assert progress_of(rides, windy_things) == list.repeat(1, 6)
    as { side <> ": each ride counts goal 13938" }
  assert told_state(rides, windy_things, 2)
    as { side <> ": the sixth ride makes the quest Achieved" }
  let play = handed_in(play, windy_things)
  game_client.close(play.game)
  login_support.stop(started)
}

fn rides_without_the_quest(tables: table_store.Tables) -> Nil {
  let #(play, started) =
    entered(tables:, name: "Idle Rider", faction: exile, held: [])
  let #(play, rides) = ridden_six_times(play)
  assert list.length(throws_of(rides, play.player)) == 6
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
  played_quest_support.entered(
    tables:,
    name:,
    faction:,
    held:,
    world_id: 1061,
    world_zone_id: 1936,
    position: beside,
    recorded: genesis_prime.load_migrations(),
    filled:,
  )
}

fn filled(database: String) -> Nil {
  let stands =
    list.append(
      list.map(devils, fn(at) { #(dust_devil, 23_813, 219, at) }),
      list.map(kill_stands(), fn(at) { #(kill_creature, 24_676, 1238, at) }),
    )
  list.each(stands, fn(stand) {
    let #(creature, display, faction, at) = stand
    content_support.change(
      database:,
      sql: "insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values ('server_choice', 0, "
        <> int.to_string(creature)
        <> ", 1061, 1936, "
        <> coordinates(at)
        <> ", 0, 0, 0, "
        <> int.to_string(display)
        <> ", 0, "
        <> int.to_string(faction)
        <> ", "
        <> int.to_string(faction)
        <> ", 0, 0)",
    )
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

/// The frames' casts of the dust devil's throw on the player.
fn throws_of(frames: List(Frame), player: Int) -> List(Int) {
  bot_frames.decoded(frames, spell_started.message_id, spell_started.decode)
  |> list.filter(fn(start) {
    start.spell4_id == 39_913 && start.primary_target_unit_id == player
  })
  |> list.map(fn(start) { start.cast_id })
}
