//// Two of Farside's "collect" goals on the whole server, over real sockets, a real database
//// and the content load: the supplies that are pressed and the crystals that are broken.
//// Expected values come from these places.
//// - Quest2 6155: QuestObjective 9387, type 32, count 12, reward pane TargetGroup 8171 =
////   Creature2 27398, "Expedition Supplies - Q6155", creation type 8, activate spell 1817 of
////   2,000 ms.
//// - Quest2 7728: QuestObjectives 14080, 14088 and 14090, type 32, count 10 each, of the
////   reward panes 5987, 5988 and 5989, the Creature2 rows 38425, 38445 and 38446, plants no
////   tradeskill gathers (TradeskillHarvestingInfo 155 to 157).
//// - One broken crystal gives the ten of its goal: bezgelor, from a recording of the retail
////   quest.
//// - Quest state 2 is Achieved.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import bots/quest_bot
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/unit_create_harvest
import genesis_prime/data/message/unit_create_static
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import support/character_tables
import support/driven_time
import support/game_wire_support.{read_settled}
import support/login_support
import support/played_wire_support.{type Play, moved, struck_dead, told_state}
import tools/owned_test
import unitest

const exile = 167

const farside = 1421

const supplies = 27_398

const supplies_quest = 6155

const crystals_quest = 7728

/// Twelve supplies 2 m from the player, who stands in the middle of them.
const supply_places = [
  #(4702.0, -600.0, -6900.0),
  #(4701.73, -600.0, -6899.0),
  #(4701.0, -600.0, -6898.27),
  #(4700.0, -600.0, -6898.0),
  #(4699.0, -600.0, -6898.27),
  #(4698.27, -600.0, -6899.0),
  #(4698.0, -600.0, -6900.0),
  #(4698.27, -600.0, -6901.0),
  #(4699.0, -600.0, -6901.73),
  #(4700.0, -600.0, -6902.0),
  #(4701.0, -600.0, -6901.73),
  #(4701.73, -600.0, -6901.0),
]

/// The Focus, Power and Life Crystal, each with its place, 40 m apart.
const crystals = [
  #(38_425, #(1100.0, -960.0, -1500.0)),
  #(38_445, #(1100.0, -960.0, -1540.0)),
  #(38_446, #(1100.0, -960.0, -1580.0)),
]

// Whole server: the press crosses the unit's offer, the activate cast, the character's count, the store and the wire
pub fn quest_6155_is_finished_by_pressing_twelve_supplies_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(play, started) =
    played_wire_support.entered(
      tables: character_tables.shared(),
      setup: played_wire_support.Setup(
        name: "Supply Taker",
        faction: exile,
        level: 33,
        held: [supplies_quest],
        completed: [],
        world_id: farside,
        world_zone_id: 1424,
        position: #(4700.0, -600.0, -6900.0),
        places: [],
        stands: list.map(supply_places, stand(8, supplies, 1424, _, 23_434, 219)),
      ),
    )
  let units =
    list.map(supply_places, fn(at) {
      let assert Ok(unit_id) = supply_at(play.seen, at)
        as "the supply is in sight"
      unit_id
    })
  assert list.length(list.unique(units)) == 12 as "twelve supplies stand"

  let #(play, frames) =
    list.index_fold(units, #(play, []), fn(done, unit_id, index) {
      let #(play, frames) = done
      let #(pressed, play) = used(play, unit_id, index + 1)
      #(play, list.append(frames, pressed))
    })
  assert progress(frames, supplies_quest)
    == list.map([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], fn(count) {
      #(0, count)
    })
    as "each press counts one"
  assert told_state(frames, supplies_quest, 2)
    as "the twelfth press makes the quest Achieved"
  game_client.close(play.game)
  login_support.stop(started)
}

// Whole server: the kill of a plant crosses the unit, the map, the character and the store
pub fn quest_7728_is_finished_by_breaking_three_crystals_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let #(play, started) =
    played_wire_support.entered(
      tables:,
      setup: played_wire_support.Setup(
        name: "Crystal Breaker",
        faction: exile,
        level: 29,
        held: [crystals_quest],
        completed: [],
        world_id: farside,
        world_zone_id: 2037,
        position: #(1100.0, -960.0, -1488.0),
        places: [],
        stands: list.map(crystals, fn(crystal) {
          stand(5, crystal.0, 2037, crystal.1, 21_526, 988)
        }),
      ),
    )
  let #(play, frames) =
    list.index_fold(crystals, #(play, []), fn(done, crystal, index) {
      let #(play, frames) = done
      let #(creature, at) = crystal
      let clock = 10_000 * { index + 1 }
      let #(play, _) = moved(play, #(at.0, at.1, at.2 +. 12.0), clock)
      let assert Ok(unit_id) = crystal_of(play.seen, creature)
        as { "Creature2 " <> int.to_string(creature) <> " is in sight" }
      let #(play, fought) = struck_dead(play, unit_id, at, clock + 500)
      #(play, list.append(frames, fought))
    })
  assert progress(frames, crystals_quest) == [#(0, 10), #(1, 10), #(2, 10)]
    as "each crystal gives the ten fragments of its own goal"
  assert told_state(frames, crystals_quest, 2)
    as "the third crystal makes the quest Achieved"
  game_client.close(play.game)
  login_support.stop(started)
}

/// The unit of the supplies created within 0.5 m of the place.
fn supply_at(
  frames: List(Frame),
  at: #(Float, Float, Float),
) -> Result(Int, Nil) {
  game_wire_support.creates(frames:, decode: unit_create_static.decode)
  |> list.find(fn(unit) {
    let stood = game_client.placed_by_tail(tail: unit.tail)
    unit.creature_id == supplies
    && float.absolute_value(stood.0 -. at.0) <. 0.5
    && float.absolute_value(stood.2 -. at.2) <. 0.5
  })
  |> result.map(fn(unit) { unit.unit_id })
}

/// The unit of the crystal of the creature.
fn crystal_of(frames: List(Frame), creature: Int) -> Result(Int, Nil) {
  game_wire_support.creates(frames:, decode: unit_create_harvest.decode)
  |> list.find(fn(unit) { unit.creature_id == creature })
  |> result.map(fn(unit) { unit.unit_id })
}

/// The statement that stands one unit.
fn stand(
  entity_type: Int,
  creature: Int,
  area: Int,
  at: #(Float, Float, Float),
  display: Int,
  faction: Int,
) -> String {
  "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, facing_guess) values ('server_choice', "
  <> int.to_string(entity_type)
  <> ", "
  <> int.to_string(creature)
  <> ", "
  <> int.to_string(farside)
  <> ", "
  <> int.to_string(area)
  <> ", "
  <> float.to_string(at.0)
  <> ", "
  <> float.to_string(at.1)
  <> ", "
  <> float.to_string(at.2)
  <> ", 0, 0, 0, "
  <> int.to_string(display)
  <> ", 0, "
  <> int.to_string(faction)
  <> ", "
  <> int.to_string(faction)
  <> ", 0, 0, false)"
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
fn progress(frames: List(Frame), quest_id: Int) -> List(#(Int, Int)) {
  bot_frames.decoded(
    frames,
    quest_objective_progress.message_id,
    quest_objective_progress.decode,
  )
  |> list.filter(fn(told) { told.quest_id == quest_id })
  |> list.map(fn(told) { #(told.objective_index, told.progress) })
}
