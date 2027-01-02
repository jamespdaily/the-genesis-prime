//// Two devices of Auroria on the whole server, over a real socket, a real database and the
//// content load: the press of the stealth device of quest 6783, and the press of the data
//// device of quest 6810 with the creature its gate asks about. Expected values come from these
//// places.
//// - World 22. The first stealth device (Creature2 30516, goal 10610) stands at WorldLocation2
////   24222 and casts Spell4 34970 (2 s cast); its effect 182477 is a Stealth of 3000 ms.
//// - `opcode.0x8f5`: the unit and the stealthed bit.
//// - The data device (Creature2 31924, goal 11572) stands at WorldLocation2 24587, casts Spell4
////   1817 (2 s, Creature2.31924 activateSpellCastTime) and is shown once quest 6776 is completed
////   (Prerequisite 11579).
//// - Prerequisite 11604: type 31, comparison 2, Creature2 31923, 128 m: the device is usable only
////   while the player holds no unit of Brinlanya Moonstone that near (`0x14049ed50`), and a press
////   of it otherwise is refused with 100, TargetIsNotUseable (`Creature2.31924.gate`).
//// - That Brinlanya Moonstone stands only once the device's goal is done is the server's guess.
//// - Quest state 1 is Accepted.
//// Every wait is for bytes the server writes.

import bots/bot_frames
import bots/game_client
import bots/quest_bot
import genesis_prime/data/message/unit_stealth
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/character_tables
import support/driven_time
import support/game_wire_support
import support/login_support
import support/played_wire_support.{type Play}
import tools/owned_test
import unitest

const world = 22

const exile = 167

const stealth_device = 30_516

const data_device = 31_924

const brinlanya = 31_923

const stealth_quest = 6783

const data_quest = 6810

/// WorldLocation2 24222, the stealth device's marker.
const stealth_marker = #(
  -2105.425537109375,
  -917.3404541015625,
  -563.4043579101562,
)

/// WorldLocation2 24587, the data device's marker.
const data_marker = #(-2305.304443359375, -924.3134765625, -405.2191467285156)

// Whole server: the load's stand, the map's view, the press, the cast and the quest's count cross the unit, the character, the map and the store
pub fn a_press_of_the_stealth_device_counts_for_its_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(play, started) =
    entered(
      name: "Quiet Walker",
      held: [stealth_quest],
      completed: [],
      world_zone_id: 854,
      marker: stealth_marker,
    )
  let #(gone, play) = pressed(play, stealth_device, 1)
  assert played_wire_support.progress_of(gone, stealth_quest) == [0]
    as "the goal of the first device counts"
  assert stealth_bits(gone, play.player) == [True]
    as "the player is told it entered stealth"

  driven_time.advance(time: play.time, ms: 3000)
  let ended =
    played_wire_support.read_on(played_wire_support.Play(..play, seen: []))
  assert stealth_bits(ended.seen, play.player) == [False]
    as "3000 ms after the go the player is told it left stealth"
  game_client.close(play.game)
  login_support.stop(started)
}

// Whole server: the gate reads the units the map showed the player, and the press crosses the unit, the character, the map and the store
pub fn the_data_device_works_while_the_creature_is_away_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(play, started) = at_the_data_device("Far Walker")
  assert created(play.seen, brinlanya) == []
    as "she does not stand for a player who has not taken the data"
  let #(gone, play) = pressed(play, data_device, 1)
  assert played_wire_support.progress_of(gone, data_quest) == [0]
    as "the data is taken"
  game_client.close(play.game)
  login_support.stop(started)
}

// Whole server: the goal's count in the character changes what the unit tells the map, which shows her
pub fn the_creature_stands_once_the_data_is_taken_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(play, started) = at_the_data_device("Data Taker")
  let before = play.seen
  let #(gone, play) = pressed(play, data_device, 1)
  assert created(before, brinlanya) == [] as "not before the press"
  assert created(gone, brinlanya) != [] as "she stands once the data is taken"
  game_client.close(play.game)
  login_support.stop(started)
}

// Whole server: her 0x262 in the player's picture shuts the gate the unit reads at the press
pub fn the_data_device_is_refused_while_the_creature_is_near_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(play, started) = at_the_data_device("Near Walker")
  let #(gone, play) = pressed(play, data_device, 1)
  assert created(gone, brinlanya) != [] as "she is within 128 m of the player"
  let play = at_its_return(play, data_device)
  let #(again, play) = pressed(play, data_device, 2)
  assert bot_frames.cast_of(frames: again, client_cast_id: 2)
    == bot_frames.Refused(result: 100)
    as "the device offers nothing while she is near: TargetIsNotUseable"
  game_client.close(play.game)
  login_support.stop(started)
}

fn at_the_data_device(name: String) -> #(Play, login_support.Started) {
  entered(
    name:,
    held: [data_quest],
    completed: [6776],
    world_zone_id: 1548,
    marker: data_marker,
  )
}

/// An Exile of level 45 entered 1 m from the marker.
fn entered(
  name name: String,
  held held: List(Int),
  completed completed: List(Int),
  world_zone_id world_zone_id: Int,
  marker marker: #(Float, Float, Float),
) -> #(Play, login_support.Started) {
  played_wire_support.entered(
    tables: character_tables.shared(),
    setup: played_wire_support.Setup(
      name:,
      faction: exile,
      level: 45,
      held:,
      completed:,
      world_id: world,
      world_zone_id:,
      position: #(marker.0 +. 1.0, marker.1, marker.2),
      places: [],
      stands: [],
    ),
  )
}

/// The press of the shown unit of the creature and the 2 s of its cast: every frame the
/// server wrote for them.
fn pressed(
  play: Play,
  creature_id: Int,
  client_cast_id: Int,
) -> #(List(Frame), Play) {
  let assert Ok(unit_id) = list.last(created(play.seen, creature_id))
    as "the device is in sight"
  let #(answer, have) =
    quest_bot.activate(
      game: play.game,
      have: play.have,
      read: played_wire_support.reading(play.time),
      client_cast_id:,
      unit_id:,
    )
  driven_time.advance(time: play.time, ms: 2000)
  let #(after, have) =
    game_wire_support.read_settled(time: play.time, game: play.game, have:)
  let frames = list.append(answer.frames, after)
  #(
    frames,
    played_wire_support.Play(
      ..play,
      have:,
      seen: list.append(play.seen, frames),
    ),
  )
}

/// The play once the used device is shown again, under a new unit id, after the 30 s the
/// server holds a used object away (`used_object_release_ms`).
fn at_its_return(play: Play, creature_id: Int) -> Play {
  driven_time.advance(time: play.time, ms: 30_000)
  let #(frames, have) =
    game_wire_support.read_settled(
      time: play.time,
      game: play.game,
      have: play.have,
    )
  assert created(frames, creature_id) != [] as "the device is shown again"
  played_wire_support.Play(..play, have:, seen: list.append(play.seen, frames))
}

/// The unit ids of the creatures of this Creature2 row the frames create.
fn created(frames: List(Frame), creature_id: Int) -> List(Int) {
  game_client.creatures_created_in(frames:)
  |> list.filter(fn(unit) { unit.creature_id == creature_id })
  |> list.map(fn(unit) { unit.unit_id })
}

/// The stealthed bit of each 0x8f5 about the unit, in order.
fn stealth_bits(frames: List(Frame), unit_id: Int) -> List(Bool) {
  bot_frames.decoded(frames, unit_stealth.message_id, unit_stealth.decode)
  |> list.filter(fn(told) { told.unit_id == unit_id })
  |> list.map(fn(told) { told.stealthed == 1 })
}
