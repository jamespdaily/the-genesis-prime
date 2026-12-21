//// A creature's stack verdict on the whole server: two players' casts of one stack group on one
//// creature, over two connections, the map and the creature.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/spell_targets_removed
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/string
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  a_numbered_player_at_the_marker_ring, read_settled, refusals, ring_slot,
  the_target_at_slot_0, world_with_the_markers_creatures,
}
import support/login_support
import support/planted_table.{Integer}
import tools/owned_test

/// The frames of the message, in order.
fn of_message(frames frames: List(Frame), id id: Int) -> List(Frame) {
  list.filter(frames, fn(frame) { frame.message_id == id })
}

/// The cast ids, in the order written, of the starts of Spell4 41886 (Fissure's Debuff, which
/// holds the node on each creature a go of the proxy struck) by the unit the frames write.
fn debuff_casts(frames frames: List(Frame), by caster: Int) -> List(Int) {
  list.filter_map(of_message(frames:, id: 0x07FF), fn(frame) {
    let assert Ok(started) = spell_started.decode(frame.body)
      as "a 0x7ff the server wrote decodes"
    case started.spell4_id == 41_886 && started.caster_unit_id == caster {
      True -> Ok(started.cast_id)
      False -> Error(Nil)
    }
  })
}

/// The units each 0x811 of the frames names for a cast of the list, in order written: a unit
/// list per removal.
fn removals(
  frames frames: List(Frame),
  of casts: List(Int),
) -> List(#(Int, List(Int))) {
  list.filter_map(of_message(frames:, id: 0x0811), fn(frame) {
    let assert Ok(removed) = spell_targets_removed.decode(frame.body)
      as "a 0x811 the server wrote decodes"
    case list.contains(casts, removed.cast_id) {
      True -> Ok(#(removed.cast_id, removed.unit_ids))
      False -> Error(Nil)
    }
  })
}

// Whole server: two real connections, a real map and a real creature run together; no layer below holds the order of the creature's answer, the push-off tell and the first caster's 0x811. Evidence: group 143 type 0 in the client tables; the verdict rule.
/// Spell4 41886 (Medic, Fissure, Debuff) is of Spell4StackGroup 143, a type 0 group with a cap
/// of 1, so the creature holds one of its casts across casters. Fissure's proxy goes three
/// times, each go starting one Debuff cast on the creature, and the creature holds only the
/// last. Two Medics of level 4 stand at the marker ring. The first presses Fissure (bag index
/// 5) at the creature at slot 0 and its three gos pass: its first two casts are taken off by
/// the creature's verdict on its own next cast, and its third is held. The second player then
/// presses it, and its first cast on the creature takes the first player's third cast off:
/// the first player's client is written that 0x811 once, and nothing for the cast again when
/// the cast's own 8000 ms would end.
pub fn two_players_fissures_on_one_creature_follow_the_stack_verdict_test() -> Nil {
  use <- owned_test.run(60_000)
  // The proxy's three damage rows (Spell4Effects 94216, 94283 and 94284, each 1.0 of the
  // caster's power, dataBits00 1065353216) are cut to 0.01 (1008981770), so the six gos of the
  // two Medics do not kill the creature: a dead creature refuses every strike.
  let little = [#("dataBits00", Integer(1_008_981_770))]
  use tables <- fixture_tables.changes(edits: [
    #("Spell4Effects", 94_216, little),
    #("Spell4Effects", 94_283, little),
    #("Spell4Effects", 94_284, little),
  ])
  let time = driven_time.new()
  let started = world_with_the_markers_creatures(tables:, time:)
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
  let #(second, second_frames, second_have, _) =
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
  let first_unit =
    game_client.unit_create_player_in(frames: first_frames).unit_id
  let second_unit =
    game_client.unit_create_player_in(frames: second_frames).unit_id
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
  driven_time.advance(time:, ms: 2000)
  let #(first_read, first_have) =
    read_settled(time:, game: first, have: first_have)
  let #(second_watched, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert refusals(frames: first_read) == []
    as "opcode.0x7fc: the first player's Fissure is not refused"
  let numbers = fn(items: List(Int)) {
    string.join(list.map(items, int.to_string), "/")
  }
  let diagnose = fn(frames: List(Frame)) -> String {
    let ids = list.map(frames, fn(frame) { int.to_base16(frame.message_id) })
    let starts =
      list.map(of_message(frames:, id: 0x07FF), fn(frame) {
        let assert Ok(started) = spell_started.decode(frame.body)
        numbers([
          started.spell4_id,
          started.caster_unit_id,
          started.cast_id,
          started.primary_target_unit_id,
        ])
      })
    let gos =
      list.map(of_message(frames:, id: 0x07F4), fn(frame) {
        let assert Ok(go) = spell_go.decode(frame.body)
        let targets =
          list.map(go.targets, fn(target) {
            int.to_string(target.unit_id)
            <> "="
            <> numbers(
              list.map(target.effects, fn(effect) { effect.spell4_effects_id }),
            )
          })
        numbers([go.cast_id, go.phase]) <> ":" <> string.join(targets, ",")
      })
    "ids "
    <> string.join(ids, " ")
    <> " starts "
    <> string.join(starts, " ")
    <> " gos "
    <> string.join(gos, " ")
    <> " refused "
    <> numbers(refusals(frames:))
  }
  let assert [one, two, three] = case
    debuff_casts(frames: first_read, by: first_unit)
  {
    [_, _, _] as three_casts -> three_casts
    _ -> {
      driven_time.advance(time:, ms: 2000)
      let #(later, _) = read_settled(time:, game: first, have: first_have)
      panic as {
        "DIAG first_unit "
        <> int.to_string(first_unit)
        <> " target "
        <> int.to_string(target.unit_id)
        <> " FIRST "
        <> diagnose(first_read)
        <> " LATER "
        <> diagnose(later)
      }
    }
  }
    as "opcode.0x7ff: the proxy's three gos start Spell4 41886 on the creature three times"
  assert removals(frames: first_read, of: [one, two, three])
    == [#(one, [target.unit_id]), #(two, [target.unit_id])]
    as "opcode.0x811: the creature's verdict takes the first player's own first two casts off on its next cast; the third is held"
  assert debuff_casts(frames: second_watched, by: first_unit)
    == [one, two, three]
    as "the second player in sight reads the same three starts"
  game_client.press_ability(
    game: second,
    client_cast_id: 1,
    bag_index: 5,
    target: target.unit_id,
  )
  driven_time.advance(time:, ms: 2000)
  let #(second_read, second_have) =
    read_settled(time:, game: second, have: second_have)
  let #(first_after, first_have) =
    read_settled(time:, game: first, have: first_have)
  assert refusals(frames: second_read) == []
    as "opcode.0x7fc: the creature's verdict for the second player's equal-priority casts is a refresh, not a refusal"
  let assert [b_one, b_two, b_three] =
    debuff_casts(frames: second_read, by: second_unit)
    as "opcode.0x7ff: the second player's three gos start Spell4 41886 three times"
  assert removals(frames: first_after, of: [one, two, three])
    == [#(three, [target.unit_id])]
    as "opcode.0x811: the first player's held cast is taken off the creature once, by the second player's cast, which no list of the first player's own casts holds"
  assert removals(frames: second_read, of: [b_one, b_two, b_three])
    == [#(b_one, [target.unit_id]), #(b_two, [target.unit_id])]
    as "the second player's own first two are taken off by its own next cast, and its third stays on the creature"
  driven_time.advance(time:, ms: 10_000)
  let #(first_later, _) = read_settled(time:, game: first, have: first_have)
  let #(second_later, _) = read_settled(time:, game: second, have: second_have)
  assert removals(frames: first_later, of: [one, two, three]) == []
    as "the first player's casts end at their 8000 ms with no second 0x811: each left with its push off"
  assert removals(frames: second_later, of: [one, two, three]) == []
    as "the second player in sight reads no more for the first player's casts"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}
