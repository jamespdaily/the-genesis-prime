//// The Timed Explosives of quest 7898 on the whole server, over real sockets, a real
//// database and the content load. Expected values come from these places.
//// - Quest2 7898: QuestObjective 14039, a checklist of 8 markers (Creature2 39841), and
////   14482, a checklist of 8 explosives (39904). A checklist's progress is the bits of the
////   places counted (0x361).
//// - Creature2 39841 and 39904: each is used by its `spell4IdActivate00`, a cast of
////   `activateSpellCastTime` 2000 ms.
//// - `Prerequisite 15881` shows an explosive once goal 0 counts its own place, and hides it
////   once goal 1 does.
//// - `priv/places/grimvault.sql`: two of the Dominion hall's places, one marker and one
////   explosive on each, stood here in the order the file holds them.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import bots/quest_bot
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/unit_create_static.{type UnitCreateStatic}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/float
import gleam/int
import gleam/list
import support/character_tables
import support/driven_time
import support/game_wire_support.{read_settled}
import support/login_support
import support/played_wire_support.{type Play}
import tools/owned_test
import unitest

const timed_explosives = 7898

const marker = 39_841

const explosive = 39_904

const first_place = #(1082.573, -884.18, -1344.293)

const second_place = #(1099.666, -884.18, -1125.265)

// Whole server: the press, the count, the recheck of what is shown and the 0x262 cross the unit, the character, the map and the wire
pub fn an_explosive_shows_where_its_marker_was_pressed_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(play, started) =
    played_wire_support.entered(
      tables: character_tables.shared(),
      setup: played_wire_support.Setup(
        name: "Charge Setter",
        faction: 166,
        level: 46,
        held: [timed_explosives],
        completed: [],
        world_id: 1061,
        world_zone_id: 2127,
        position: #(first_place.0, first_place.1, first_place.2 +. 2.0),
        places: [],
        stands: stands(),
      ),
    )
  let assert [_, _] = statics(play.seen, marker) as "both markers are in sight"
  assert statics(play.seen, explosive) == [] as "and no explosive yet"
  let assert Ok(first) = at(statics(play.seen, marker), first_place)
    as "the marker of the first place"

  let #(pressed, play) = used(play, first.unit_id, 1)
  assert played_wire_support.progress_of(pressed, timed_explosives) == [0]
    as "the marker counts for goal 0"
  let assert [shown] = statics(pressed, explosive) as "one explosive comes"
  assert at([shown], first_place) == Ok(shown) as "the pressed marker's"

  let #(taken, play) = used(play, shown.unit_id, 2)
  assert progress(taken) == [#(1, 1)]
    as "goal 1 writes the bit of the first place"
  game_client.close(play.game)
  login_support.stop(started)
}

/// What the server wrote for a use of the unit and for the 2 s of its cast.
fn used(play: Play, unit_id: Int, client_cast_id: Int) -> #(List(Frame), Play) {
  let #(pressed, have) =
    quest_bot.activate(
      game: play.game,
      have: play.have,
      read: played_wire_support.reading(play.time),
      client_cast_id:,
      unit_id:,
    )
  let assert [_] = pressed.confirmed as "the server takes the press"
  driven_time.advance(time: play.time, ms: 2000)
  let #(cast, have) = read_settled(time: play.time, game: play.game, have:)
  #(list.append(pressed.frames, cast), played_wire_support.Play(..play, have:))
}

/// The objective index and the progress of each 0x361 of the quest.
fn progress(frames: List(Frame)) -> List(#(Int, Int)) {
  game_wire_support.of_id(frames, quest_objective_progress.message_id)
  |> list.filter_map(fn(frame) {
    case quest_objective_progress.decode(frame.body) {
      Ok(told) if told.quest_id == timed_explosives ->
        Ok(#(told.objective_index, told.progress))
      _ -> Error(Nil)
    }
  })
}

/// The units of the creature the frames create.
fn statics(frames: List(Frame), creature: Int) -> List(UnitCreateStatic) {
  game_wire_support.creates(frames:, decode: unit_create_static.decode)
  |> list.filter(fn(unit) { unit.creature_id == creature })
}

/// The unit among these created within 1 m of the place, across the floor.
fn at(
  units: List(UnitCreateStatic),
  place: #(Float, Float, Float),
) -> Result(UnitCreateStatic, Nil) {
  list.find(units, fn(unit) {
    let stood = game_client.placed_by_tail(tail: unit.tail)
    float.absolute_value(stood.0 -. place.0) <. 1.0
    && float.absolute_value(stood.2 -. place.2) <. 1.0
  })
}

/// The statements that stand the two markers and then the two explosives.
fn stands() -> List(String) {
  list.flat_map([marker, explosive], fn(creature) {
    list.map([first_place, second_place], fn(place) {
      "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, facing_guess) values ('client', 10, "
      <> int.to_string(creature)
      <> ", 1061, 2127, "
      <> float.to_string(place.0)
      <> ", "
      <> float.to_string(place.1)
      <> ", "
      <> float.to_string(place.2)
      <> ", 0, 0, 0, 24352, 0, 219, 219, 0, 0, false)"
    })
  })
}
