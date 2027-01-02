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
//// - Creature2 38448, 38449 and 38450 are the crystals' visual creatures, CreationTypeEnum 10
////   with display 26848 and no activate spell: what a player sees, bound to the crystal the
////   client's map holds (a 'PROp' record of World 1421's area files).
//// - The crystals a player breaks stand where bezgelor 3211739ae stands them, up to 4.4 above
////   the floor; the player stands on the client's floor under each
////   (`scripts/data/dungeon_scan.py floors 1421`, the lowest where there is more than one).
//// - Quest state 2 is Achieved.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/fight_bot
import bots/game_client
import bots/quest_bot
import genesis_prime/data/message/unit_create_harvest
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import support/character_tables
import support/driven_time
import support/game_wire_support
import support/login_support
import support/played_wire_support.{
  type Play, Play, moved, struck_dead, told_state,
}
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

/// The six crystals: the creature a player breaks and its place, the floor under it, and the
/// visual creature, its faction, its map prop and the prop's place. The first three are one of
/// each kind.
const crystals = [
  #(
    #(38_425, #(1194.0, -960.5, -1397.0), -964.9),
    #(38_448, 988, 2_326_637, #(1194.412, -964.472, -1397.695)),
  ),
  #(
    #(38_445, #(1096.0, -957.5, -1505.0), -960.9),
    #(38_449, 988, 2_326_638, #(1096.705, -960.624, -1506.068)),
  ),
  #(
    #(38_446, #(1013.0, -947.5, -1469.0), -951.53),
    #(38_450, 219, 2_326_639, #(1014.161, -951.382, -1470.019)),
  ),
  #(
    #(38_425, #(1202.0, -964.5, -1672.0), -965.72),
    #(38_448, 988, 2_326_636, #(1201.898, -966.025, -1672.776)),
  ),
  #(
    #(38_445, #(1095.0, -958.5, -1585.0), -963.34),
    #(38_449, 988, 2_326_633, #(1095.455, -959.52, -1585.313)),
  ),
  #(
    #(38_446, #(1025.0, -948.5, -1623.0), -952.27),
    #(38_450, 219, 2_326_634, #(1025.495, -949.397, -1623.166)),
  ),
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
        stands: list.map(supply_places, stand(
          8,
          supplies,
          1424,
          _,
          23_434,
          219,
          0,
        )),
      ),
    )
  let units =
    played_wire_support.statics(play.seen, supplies)
    |> list.map(fn(unit) { unit.unit_id })
  assert list.length(list.unique(units)) == 12 as "twelve supplies stand"

  let #(play, frames) =
    list.index_fold(units, #(play, []), fn(done, unit_id, index) {
      let #(play, frames) = done
      let #(pressed, play) = played_wire_support.used(play, unit_id, index + 1)
      #(play, list.append(frames, pressed))
    })
  assert played_wire_support.progress_in(frames, supplies_quest)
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
    among_the_crystals(tables:, name: "Crystal Breaker", held: [crystals_quest])

  let #(play, frames) =
    list.index_fold(
      list.take(crystals, 3),
      #(play, []),
      fn(done, crystal, index) {
        let #(play, frames) = done
        let #(play, fought) = broken_from_the_floor(play, crystal.0, index)
        let #(creature, _, prop_id, at) = crystal.1
        let play =
          assert_only_seen(play, creature, prop_id, at, 10_000 * index + 5000)
        #(play, list.append(frames, fought))
      },
    )
  assert played_wire_support.progress_in(frames, crystals_quest)
    == [#(0, 10), #(1, 10), #(2, 10)]
    as "each crystal gives the ten fragments of its own goal"
  assert told_state(frames, crystals_quest, 2)
    as "the third crystal makes the quest Achieved"
  game_client.close(play.game)
  login_support.stop(started)
}

// Whole server: a strike from the client's floor crosses the map's units and the combat
/// A player who holds neither quest sees all six crystals, as a done goal hides its own.
pub fn a_player_on_the_floor_breaks_each_of_the_six_crystals_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let #(play, started) =
    among_the_crystals(tables:, name: "Floor Striker", held: [])
  let play =
    list.index_fold(crystals, play, fn(play, crystal, index) {
      broken_from_the_floor(play, crystal.0, index).0
    })
  game_client.close(play.game)
  login_support.stop(started)
}

/// An Exile of level 29 in Bio-Dome 3 with the six crystals and their visual creatures.
fn among_the_crystals(
  tables tables: table_store.Tables,
  name name: String,
  held held: List(Int),
) -> #(Play, login_support.Started) {
  played_wire_support.entered(
    tables:,
    setup: played_wire_support.Setup(
      name:,
      faction: exile,
      level: 29,
      held:,
      completed: [],
      world_id: farside,
      world_zone_id: 2037,
      position: #(1100.0, -960.0, -1510.0),
      places: [],
      stands: list.flat_map(crystals, fn(crystal) {
        let #(creature, at, _) = crystal.0
        let #(visual, faction, prop_id, prop_at) = crystal.1
        [
          stand(5, creature, 2037, at, 21_526, 988, 0),
          stand(10, visual, 2037, prop_at, 26_848, faction, prop_id),
        ]
      }),
    ),
  )
}

/// The player, on the floor under the crystal and 12 m from it, strikes it until it breaks:
/// what the server wrote for the fight.
fn broken_from_the_floor(
  play: Play,
  crystal: #(Int, #(Float, Float, Float), Float),
  index: Int,
) -> #(Play, List(Frame)) {
  let #(creature, at, floor) = crystal
  let clock = 10_000 * { index + 1 }
  let #(play, _) = moved(play, #(at.0, floor, at.2 +. 12.0), clock)
  let assert Ok(unit_id) = crystal_of(play.seen, creature, at)
    as {
      "Creature2 "
      <> int.to_string(creature)
      <> " is in sight at x "
      <> float.to_string(at.0)
    }
  struck_dead(play, unit_id, at, clock + 500)
}

/// The unit of the crystal of the creature that was created within 1 m of the place.
fn crystal_of(
  frames: List(Frame),
  creature: Int,
  at: #(Float, Float, Float),
) -> Result(Int, Nil) {
  game_wire_support.creates(frames:, decode: unit_create_harvest.decode)
  |> list.find(fn(unit) {
    let place = game_client.placed_by_tail(tail: unit.tail)
    unit.creature_id == creature
    && float.absolute_value(place.0 -. at.0) <. 1.0
    && float.absolute_value(place.2 -. at.2) <. 1.0
  })
  |> result.map(fn(unit) { unit.unit_id })
}

/// The unit of the visual creature among these: it is sent with the crystal's model, takes no
/// press and no strike, and is still there.
fn assert_only_seen(
  play: Play,
  creature: Int,
  prop_id: Int,
  at: #(Float, Float, Float),
  clock: Int,
) -> Play {
  let assert Ok(unit) =
    played_wire_support.statics(play.seen, creature)
    |> played_wire_support.static_at(at)
    as { "Creature2 " <> int.to_string(creature) <> " is in sight" }
  assert unit.tail.display_info_id == 26_848 as "with the crystal's model"
  assert unit.tail.world_object_id == prop_id as "bound to the map's prop"
  let #(pressed, have) =
    quest_bot.activate(
      game: play.game,
      have: play.have,
      read: played_wire_support.reading(play.time),
      client_cast_id: play.cast_id,
      unit_id: unit.unit_id,
    )
  assert pressed.confirmed == [] as "the server refuses a press of it"
  assert pressed.progress == [] as "and counts nothing for it"
  game_client.face(
    game: play.game,
    yaw: game_client.yaw_toward(from: #(at.0, at.2 +. 12.0), target: #(
      at.0,
      at.2,
    )),
    clock:,
  )
  game_client.press_ability(
    game: play.game,
    client_cast_id: play.cast_id + 1,
    bag_index: fight_bot.paralytic_surge.bag_index,
    target: unit.unit_id,
  )
  let #(taken, have) =
    game_wire_support.read_settled(time: play.time, game: play.game, have:)
  driven_time.advance(time: play.time, ms: 2000)
  let #(after, have) =
    game_wire_support.read_settled(time: play.time, game: play.game, have:)
  let struck = list.append(taken, after)
  assert !fight_bot.struck_or_missed(struck, unit.unit_id)
    as "no strike takes it"
  assert !list.contains(
    game_wire_support.destroyed_units(
      list.flatten([play.seen, pressed.frames, struck]),
    ),
    unit.unit_id,
  )
    as "and it stays when its crystal breaks"
  Play(..play, have:, cast_id: play.cast_id + 100)
}

/// The statement that stands one unit.
fn stand(
  entity_type: Int,
  creature: Int,
  area: Int,
  at: #(Float, Float, Float),
  display: Int,
  faction: Int,
  prop_id: Int,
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
  <> ", "
  <> int.to_string(prop_id)
  <> ", 0, false)"
}
