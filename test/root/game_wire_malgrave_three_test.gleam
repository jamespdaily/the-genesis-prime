//// Two Malgrave quests on the whole server, over real sockets, a real database and the
//// content load: the Fire Flowers that come from blooms and Fangstems, and the Marcel Vinos
//// who takes the quest the first one gives. Expected values come from these places.
//// - Quest2 7388: QuestObjective 13607, type 32, count 30. Creature2 36061 "Scorchbloom"
////   (activate spell 448) and the Fangstems 35987, 62094 and 62111 (no activate spell) link it
////   by `questAnimStateId`. One Fire Flower for each Fangstem is the server's guess.
//// - Quest2 7176 needs 7173, 7174 and 7175 completed. Its goals are a use of the Secret Rock
////   (QuestObjective 13271, Creature2 35186) and a kill of the Merciless Mek (13272,
////   Creature2 34862). Creature2 34746 gives it and is shown while it is neither achieved nor
////   completed (Prerequisite 16476); 41904 receives it (`questIdReceive00`), and the server
////   shows it in the opposite states, as its own row's gate can never hold for the quest.
//// - The displays, outfits and factions of the units are those the world database records.
//// - Quest state 2 is Achieved, 3 Completed.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import support/game_wire_support
import support/login_support
import support/played_wire_support.{type Play}
import tools/owned_test
import unitest

const exile = 167

const dominion = 166

const malgrave = 1061

const blooms_quest = 7388

const vinos_quest = 7176

const bloom = 36_061

const giver = 34_746

const receiver = 41_904

const secret_rock = 35_186

const merciless_mek = 34_862

/// The Quest2Reward row of 7176's medium armour, one of its seven choices.
const vinos_reward = 3879

/// Twenty-eight Scorchblooms within 3 m of the player, who stands in the middle of them.
const bloom_places = [
  #(2903.0, -820.0, 3300.0),
  #(2902.92, -820.0, 3300.69),
  #(2902.68, -820.0, 3301.35),
  #(2902.3, -820.0, 3301.93),
  #(2901.79, -820.0, 3302.41),
  #(2901.19, -820.0, 3302.76),
  #(2900.52, -820.0, 3302.95),
  #(2899.83, -820.0, 3302.99),
  #(2899.14, -820.0, 3302.87),
  #(2898.5, -820.0, 3302.6),
  #(2897.94, -820.0, 3302.18),
  #(2897.49, -820.0, 3301.64),
  #(2897.18, -820.0, 3301.03),
  #(2897.02, -820.0, 3300.35),
  #(2897.02, -820.0, 3299.65),
  #(2897.18, -820.0, 3298.97),
  #(2897.49, -820.0, 3298.36),
  #(2897.94, -820.0, 3297.82),
  #(2898.5, -820.0, 3297.4),
  #(2899.14, -820.0, 3297.13),
  #(2899.83, -820.0, 3297.01),
  #(2900.52, -820.0, 3297.05),
  #(2901.19, -820.0, 3297.24),
  #(2901.79, -820.0, 3297.59),
  #(2902.3, -820.0, 3298.07),
  #(2902.68, -820.0, 3298.65),
  #(2902.92, -820.0, 3299.31),
  #(2900.0, -820.0, 3297.0),
]

/// Two Fangstems, far from the blooms and from each other. Each strikes back, and a third
/// kill in a row is more than the character's health lasts.
const fangstems = [
  #(35_987, #(2900.0, -820.0, 3360.0)),
  #(62_094, #(2960.0, -820.0, 3360.0)),
]

// Whole server: the press and the kill cross the unit, the map, the character's count, the store and the wire
pub fn quest_7388_is_finished_by_blooms_and_fangstems_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let #(play, started) =
    entered(
      tables:,
      name: "Flower Picker",
      faction: exile,
      held: [blooms_quest],
      completed: [],
      world_zone_id: 1942,
      position: #(2900.0, -820.0, 3300.0),
      stands: list.append(
        list.map(bloom_places, fn(at) {
          stand(8, bloom, 1942, at, 23_198, 0, 219)
        }),
        list.map(fangstems, fn(fangstem) {
          stand(0, fangstem.0, 1942, fangstem.1, 28_697, 0, 239)
        }),
      ),
    )
  let units =
    played_wire_support.statics(play.seen, bloom)
    |> list.map(fn(unit) { unit.unit_id })
    |> list.unique
  assert list.length(units) == 28 as "twenty-eight blooms stand"

  let #(play, frames) =
    list.index_fold(units, #(play, []), fn(done, unit_id, index) {
      let #(play, frames) = done
      let #(pressed, play) = played_wire_support.used(play, unit_id, index + 1)
      #(play, list.append(frames, pressed))
    })
  assert played_wire_support.progress_in(frames, blooms_quest)
    == counts(from: 1, to: 28)
    as "each press counts one"

  let #(play, fought) =
    list.index_fold(fangstems, #(play, []), fn(done, fangstem, index) {
      let #(play, frames) = done
      let at = fangstem.1
      let clock = 100_000 * { index + 1 }
      let #(play, _) =
        played_wire_support.moved(play, #(at.0, at.1, at.2 +. 12.0), clock)
      let #(play, struck) =
        played_wire_support.killed(play, fangstem.0, at, clock + 500)
      #(play, list.append(frames, struck))
    })
  assert played_wire_support.progress_in(fought, blooms_quest)
    == counts(from: 29, to: 30)
    as "each Fangstem's death counts one"
  assert played_wire_support.told_state(fought, blooms_quest, 2)
    as "the second Fangstem makes the quest Achieved"
  game_client.close(play.game)
  login_support.stop(started)
}

// Whole server: the goals, the character's hidden set and the map's view decide who is shown
pub fn marcel_vinos_stands_once_his_quest_is_achieved_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let #(play, started) = at_fort_dominus(tables:, name: "Quest Holder")
  assert shown(play.seen, giver) != [] as "the giver is shown at the entry"
  assert shown(play.seen, receiver) == []
    as "and the receiver is hidden while the quest is open"

  let #(play, achieved) = achieved_7176(play)
  assert shown(achieved, receiver) != []
    as "the receiver is shown once the quest is achieved"
  assert gone(achieved, play.seen, giver) as "and the giver leaves"

  let handed =
    played_wire_support.handed_in_at(play, vinos_quest, reward_id: vinos_reward)
  let after = list.drop(handed.seen, list.length(play.seen))
  assert !gone(after, handed.seen, receiver)
    as "the receiver stays once the quest is completed"
  game_client.close(handed.game)
  login_support.stop(started)
}

// Whole server: the turn-in crosses the map's view of the receiver, the character and the store
pub fn quest_7176_is_handed_in_to_marcel_vinos_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let #(play, started) = at_fort_dominus(tables:, name: "Quest Bringer")
  let #(play, _) = achieved_7176(play)
  let handed =
    played_wire_support.handed_in_at(play, vinos_quest, reward_id: vinos_reward)
  game_client.close(handed.game)
  login_support.stop(started)
}

/// A Dominion character holding quest 7176 beside the two Marcel Vinos, the Secret Rock and
/// the Merciless Mek.
fn at_fort_dominus(
  tables tables: table_store.Tables,
  name name: String,
) -> #(Play, login_support.Started) {
  entered(
    tables:,
    name:,
    faction: dominion,
    held: [vinos_quest],
    completed: [7173, 7174, 7175],
    world_zone_id: 1841,
    position: #(1519.0, -961.0, 4035.0),
    stands: [
      stand(0, giver, 1841, #(1522.2, -961.0, 4034.4), 28_323, 8728, 170),
      stand(0, receiver, 1841, #(1516.1, -961.0, 4036.6), 28_323, 8728, 170),
      stand(10, secret_rock, 1841, #(1519.0, -961.0, 4033.0), 22_337, 0, 0),
      stand(0, merciless_mek, 1841, #(1519.0, -961.0, 3960.0), 28_790, 0, 267),
    ],
  )
}

/// The Secret Rock used and the Merciless Mek killed, and the player back among the two
/// Marcel Vinos: the play and what the server wrote from the use on.
fn achieved_7176(play: Play) -> #(Play, List(Frame)) {
  let before = list.length(play.seen)
  let rock =
    game_wire_support.object_unit_of(
      frames: play.seen,
      creature_id: secret_rock,
    )
  let #(_, play_after_use) = played_wire_support.used(play, rock, 1)
  let mek = #(1519.0, -961.0, 3960.0)
  let #(play, _) =
    played_wire_support.moved(
      play_after_use,
      #(mek.0, mek.1, mek.2 +. 12.0),
      100_000,
    )
  let #(play, _) = played_wire_support.killed(play, merciless_mek, mek, 100_500)
  let #(play, _) =
    played_wire_support.moved(play, #(1519.0, -961.0, 4035.0), 200_000)
  let frames = list.drop(play.seen, before)
  assert played_wire_support.told_state(frames, vinos_quest, 2)
    as { "Quest2 " <> int.to_string(vinos_quest) <> " is achieved" }
  #(play, frames)
}

/// The unit ids of the creatures of the Creature2 id the frames create.
fn shown(frames: List(Frame), creature: Int) -> List(Int) {
  game_client.creatures_created_in(frames:)
  |> list.filter(fn(unit) { unit.creature_id == creature })
  |> list.map(fn(unit) { unit.unit_id })
}

/// Whether the frames destroy the newest unit of the creature that `all` creates.
fn gone(frames: List(Frame), all: List(Frame), creature: Int) -> Bool {
  case list.last(shown(all, creature)) {
    Ok(unit_id) ->
      list.contains(game_wire_support.destroyed_units(frames), unit_id)
    Error(Nil) -> False
  }
}

fn counts(from from: Int, to to: Int) -> List(#(Int, Int)) {
  int.range(from: to, to: from - 1, with: [], run: fn(counted, count) {
    [#(0, count), ..counted]
  })
}

/// A character of level 45 on World 1061 with these quests and units.
fn entered(
  tables tables: table_store.Tables,
  name name: String,
  faction faction: Int,
  held held: List(Int),
  completed completed: List(Int),
  world_zone_id world_zone_id: Int,
  position position: #(Float, Float, Float),
  stands stands: List(String),
) -> #(Play, login_support.Started) {
  played_wire_support.entered(
    tables:,
    setup: played_wire_support.Setup(
      name:,
      faction:,
      level: 45,
      held:,
      completed:,
      world_id: malgrave,
      world_zone_id:,
      position:,
      places: [],
      stands:,
    ),
  )
}

/// The statement that stands one unit on World 1061.
fn stand(
  entity_type: Int,
  creature: Int,
  area: Int,
  at: #(Float, Float, Float),
  display: Int,
  outfit: Int,
  faction: Int,
) -> String {
  played_wire_support.stand(
    entity_type:,
    creature:,
    world: malgrave,
    area:,
    at:,
    display:,
    outfit:,
    faction:,
    prop: 0,
  )
}
