//// A creature's gate on the casts it holds, on the whole server: two players' presses of one
//// spell on one creature, over two connections, the map and the creature. Every wait is for
//// bytes the server writes, with a deadline a passing test never reaches. The tree, the logins
//// and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/unit_health
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/function
import gleam/list
import gleam/option.{None}
import support/character_tables
import support/content_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  a_numbered_player_at_the_marker_ring, read_settled, refusals, ring_slot,
  the_target_at_slot_0, world_over_content,
}
import support/login_support
import support/planted_table.{Integer}
import tools/owned_test

/// How many 0x937 the frames hold for the unit: one for each blow of a row that landed on it
/// (the creature tells its health after each hit).
fn health_news_of(frames frames: List(Frame), unit unit_id: Int) -> Int {
  list.count(frames, fn(frame) {
    case frame.message_id == unit_health.message_id {
      True -> {
        let assert Ok(news) = unit_health.decode(frame.body)
          as "a 0x937 the server wrote decodes"
        news.unit_id == unit_id
      }
      False -> False
    }
  })
}

/// The blows that reached the creature at ring slot 0 from the first player's press of Fissure
/// (bag index 5) and then from the second player's, when the damage row of Fissure's first go
/// (Spell4Effects 94216) is gated by this condition on the creature's own casts, as (type,
/// comparison, objectId, value). The creature holds up to six casts of Fissure's Debuff (Spell4
/// 41886, of stack group 143, whose cap the test raises from 1), so each go's cast stays held
/// while the next goes; the proxy's three damage rows are cut to 0.01 of the caster's power so
/// six gos do not kill the creature, and its avoid multiplier is set to 0.0 so no seeded roll
/// deflects a strike.
fn blows_of_two_presses(condition: #(Int, Int, Int, Int)) -> #(Int, Int) {
  let little = [#("dataBits00", Integer(1_008_981_770))]
  let #(gate_type, comparison, object_id, value) = condition
  use tables <- fixture_tables.changes(edits: [
    #("Spell4Effects", 94_216, [
      #("dataBits00", Integer(1_008_981_770)),
      #("prerequisiteIdTargetApply", Integer(13_148)),
    ]),
    #("Spell4Effects", 94_283, little),
    #("Spell4Effects", 94_284, little),
    #("Spell4StackGroup", 143, [#("stackCap", Integer(6))]),
    #("Prerequisite", 13_148, [
      #("prerequisiteTypeId0", Integer(gate_type)),
      #("prerequisiteComparisonId0", Integer(comparison)),
      #("objectId0", Integer(object_id)),
      #("value0", Integer(value)),
    ]),
    #("Creature2Difficulty", 2, [
      #("unitPropertyMultiplier101", planted_table.Float(0.0)),
    ]),
  ])
  let time = driven_time.new()
  let started =
    world_over_content(
      folder: content_support.fixture_folder,
      content: character_tables.content_over(tables:),
      tables:,
      time:,
      tutorial: False,
      numbers: function.identity,
    )
  let #(first, first_frames, first_have, _) =
    a_numbered_player_at_the_marker_ring(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      faction_id: 167,
      sixth: 0,
      level: 4,
      saved_experience: None,
    )
  let #(second, _, second_have, _) =
    a_numbered_player_at_the_marker_ring(
      started:,
      number: 2,
      character_name: "Yan Ro",
      class_id: 4,
      faction_id: 167,
      sixth: 0,
      level: 4,
      saved_experience: None,
    )
  let target = the_target_at_slot_0(frames: first_frames)
  let slot = ring_slot(index: 0)
  let toward =
    game_client.yaw_toward(from: #(slot.0 +. 12.0, slot.2), target: #(
      slot.0,
      slot.2,
    ))
  game_client.face(game: first, yaw: toward, clock: 100)
  game_client.face(game: second, yaw: toward, clock: 100)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  game_client.press_ability(
    game: first,
    client_cast_id: 1,
    bag_index: 5,
    target: target.unit_id,
  )
  // The press is read back before the clock moves, as the stack test does: it is still in the
  // socket until the connection has taken it.
  let #(first_pressed, first_have) =
    read_settled(time:, game: first, have: first_have)
  driven_time.advance(time:, ms: 2000)
  let #(first_advanced, _first_have) =
    read_settled(time:, game: first, have: first_have)
  let first_read = list.append(first_pressed, first_advanced)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  assert refusals(frames: first_read) == []
    as "opcode.0x7fc: the first player's Fissure is not refused"
  game_client.press_ability(
    game: second,
    client_cast_id: 1,
    bag_index: 5,
    target: target.unit_id,
  )
  let #(second_pressed, second_have) =
    read_settled(time:, game: second, have: second_have)
  driven_time.advance(time:, ms: 2000)
  let #(second_advanced, _) =
    read_settled(time:, game: second, have: second_have)
  let second_read = list.append(second_pressed, second_advanced)
  assert refusals(frames: second_read) == []
    as "opcode.0x7fc: the second player's Fissure is not refused"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
  #(
    health_news_of(frames: first_read, unit: target.unit_id),
    health_news_of(frames: second_read, unit: target.unit_id),
  )
}

// Whole server: two real connections, a real map and a real creature run together; no layer below holds the creature's reading of the casts of two casters at a gate. Evidence: `Prerequisite.prerequisiteTypeId.59` and `.15` read the casts of every caster (`0x1404a4f60`, `0x1404a4ec0`).
/// The first go's blow needs three casts of Fissure's Debuff held on the creature (type 59,
/// at least 3, of Spell4 41886). The first player's press meets none at its first go, so lands
/// two blows. The second player's press meets the three casts the first player's gos left, so
/// its first blow lands too: the sum reads the casts of the other caster.
pub fn two_players_casts_of_one_spell_on_one_creature_sum_for_type_59_test() -> Nil {
  use <- owned_test.run(60_000)
  assert blows_of_two_presses(#(59, 4, 41_886, 3)) == #(2, 3)
    as "the first player's first go finds no cast, its other two go; the second player's three gos find the first player's three casts and all land"
}

// Whole server: a gate on a cast of another player's is answered by the creature from its ledger as the press goes through the map and the connection, which no layer below holds
/// The first go's blow needs no cast of Spell4 41886 held on the creature (type 15, comparison
/// 2). The first player's press meets none, so lands its three blows. The second player's press
/// meets the casts the first player's gos left, so its first blow fails the gate and it lands
/// two: the gate reads the casts of another player.
pub fn a_player_cast_whose_gate_reads_another_players_cast_on_the_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  assert blows_of_two_presses(#(15, 2, 0, 41_886)) == #(3, 2)
    as "the second player's first blow is lost because of a cast of the first player's"
}
