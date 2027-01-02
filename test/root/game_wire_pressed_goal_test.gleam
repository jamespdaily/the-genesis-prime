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
////   with display 26848 and no activate spell: what a player sees where a crystal stands.
//// - Quest state 2 is Achieved.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/fight_bot
import bots/game_client
import bots/quest_bot
import genesis_prime/data/message/unit_create_harvest
import genesis_prime/data/message/unit_destroyed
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

/// Each crystal's visual creature, at its crystal's place, with its Creature2 faction.
const visuals = [
  #(38_448, #(1100.0, -960.0, -1500.0), 988),
  #(38_449, #(1100.0, -960.0, -1540.0), 988),
  #(38_450, #(1100.0, -960.0, -1580.0), 219),
]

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
        stands: list.append(
          list.map(crystals, fn(crystal) {
            stand(5, crystal.0, 2037, crystal.1, 21_526, 988)
          }),
          list.map(visuals, fn(visual) {
            stand(10, visual.0, 2037, visual.1, 26_848, visual.2)
          }),
        ),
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
  assert played_wire_support.progress_in(frames, crystals_quest)
    == [#(0, 10), #(1, 10), #(2, 10)]
    as "each crystal gives the ten fragments of its own goal"
  assert told_state(frames, crystals_quest, 2)
    as "the third crystal makes the quest Achieved"
  let play =
    list.index_fold(visuals, play, fn(play, visual, index) {
      let #(creature, at, _) = visual
      let clock = 40_000 + 10_000 * index
      let #(play, _) = moved(play, #(at.0, at.1, at.2 +. 12.0), clock)
      assert_only_seen(play, creature, at, clock + 500)
    })
  game_client.close(play.game)
  login_support.stop(started)
}

/// The unit of the crystal of the creature.
fn crystal_of(frames: List(Frame), creature: Int) -> Result(Int, Nil) {
  game_wire_support.creates(frames:, decode: unit_create_harvest.decode)
  |> list.find(fn(unit) { unit.creature_id == creature })
  |> result.map(fn(unit) { unit.unit_id })
}

/// The unit of the visual creature among these: it is sent with the crystal's model, takes no
/// press and no strike, and is still there.
fn assert_only_seen(
  play: Play,
  creature: Int,
  at: #(Float, Float, Float),
  clock: Int,
) -> Play {
  let assert [unit] = played_wire_support.statics(play.seen, creature)
    as { "Creature2 " <> int.to_string(creature) <> " is in sight" }
  assert unit.tail.display_info_id == 26_848 as "with the crystal's model"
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
  assert !list.any(list.append(pressed.frames, struck), destroys(
      _,
      unit.unit_id,
    ))
    && !list.any(play.seen, destroys(_, unit.unit_id))
    as "and it stays when its crystal breaks"
  Play(..play, have:, cast_id: play.cast_id + 100)
}

/// Whether the frame takes the unit away.
fn destroys(frame: Frame, unit_id: Int) -> Bool {
  frame.message_id == unit_destroyed.message_id
  && result.map(unit_destroyed.decode(frame.body), fn(gone) {
    gone.unit_id == unit_id
  })
  == Ok(True)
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
