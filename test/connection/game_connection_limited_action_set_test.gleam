//// The builder's save, 0xB1, on the game connection (`genesis_prime/connection/connection`): the rule
//// is `limited_action_set_test`'s and the character's own rows are `character_rows_c4_test`'s;
//// this keeps the connection's answer of a save that changes the tiers, in order, and the
//// refusal of one the points cannot cover. Expected values come from these places.
//// - `opcode.0xb1` and the sitting's saves (`limited_action_set_support.save_a` and the
////   others): the client sends one 0xB1 inside 0x038C from the world.
//// - `opcode.0xb2`: the builder redraws from the bar the server has set with 0x019D, so the
////   answer is 0x019D then 0xB2; the tiers (0x01A0) and the points (0x0169) come before 0xB2.
//// - `XpPerLevel.abilityPointsPerLevel`: a Spellslinger of level 10 has 1 point.

import character/ability/ability_points_support
import character/ability/limited_action_set_support as limited
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import genesis_prime/unit/exchange
import gleam/list
import gleam/option.{None}
import shared/spell/ability_book_support
import support/connection_rule_support as support
import support/game_connection_support as connection_support
import tools/owned_test

/// A Spellslinger of the level in the world.
fn in_world_at_level(level level: Int) -> game_connection.State {
  in_world_as(class_id: limited.spellslinger, level:)
}

/// A player of the class and level in the world.
fn in_world_as(
  class_id class_id: Int,
  level level: Int,
) -> game_connection.State {
  connection_support.entered_as(
    store.Character(
      ..connection_support.world_character(),
      class_id: ClassId(class_id),
      faction_id: limited.faction,
      level:,
    ),
  ).0
}

/// A 0xB1 with this body, inside 0x038C.
fn saved(body body: BitArray) -> BitArray {
  connection_support.world_message(message_id: 0x00B1, body:)
}

/// The connection after a 0xB1 of this body, the step and the frames it wrote to the player.
fn sent(
  state state: game_connection.State,
  body body: BitArray,
) -> #(
  game_connection.State,
  step.ConnectionStep(exchange.Request),
  List(Frame),
) {
  let #(state, taken) = connection_support.read(state:, bytes: saved(body:))
  #(state, taken, connection_support.written(taken:))
}

/// The tiers above 1 the 0x01A0 among frames holds in set 0, as (Spell4Base, tier).
fn raised_in(frames frames: List(Frame)) -> List(#(Int, Int)) {
  ability_book_support.tiers_in(frames:)
  |> list.filter(fn(entry) { entry.tier > 1 })
  |> list.map(fn(entry) { #(entry.spell4_base_id, entry.tier) })
}

pub fn a_0xb1_with_tier_changes_is_answered_in_order_and_a_save_the_points_cannot_cover_is_refused_on_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  // A Spellslinger of level 10 has 1 point (XpPerLevel). Quick Draw (27638) to tier 2 costs
  // 1 and Charged Shot (20684) to tier 2 costs 1 (Spell4 abilityPointCost).
  let state = in_world_at_level(level: 10)
  let #(state, taken, frames) =
    sent(state:, body: limited.tiering([#(27_638, 2)]))
  assert list.map(frames, fn(frame) { frame.message_id })
    == [0x019D, 0x01A0, 0x0169, 0x01A3, 0x00B2]
    as "opcode.0xb2: 0x01A0 and 0x0169 come before 0xB2, so the redraw it triggers already shows the new book"
  assert limited.the_action_set(frames:).result == 1
  assert raised_in(frames:) == [#(27_638, 2), #(52_215, 2)]
    as "the 0x01A0 names Quick Draw and its alternate at tier 2 in set 0"
  assert ability_points_support.points_in(frames:) == [#(0, 1)]
    as "the one point of level 10 is spent"
  assert support.asked(taken) == None as "nothing waits on the store"
  let #(state, taken, frames) =
    sent(state:, body: limited.tiering([#(20_684, 2)]))
  assert list.map(frames, fn(frame) { frame.message_id })
    == [0x019D, 0x01A3, 0x00B2]
    as "a refusal is the held set, the held AMPs and 0xB2 only: no 0x01A0 and no 0x0169"
  assert limited.the_action_set(frames:).result == 42
    as "Charged Shot's tier 2 costs 1 point and the one point of level 10 is spent on Quick Draw"
  assert limited.the_answer_bit(frames:) == 0
  assert !support.stops(taken)
  let #(_, _, frames) =
    sent(state:, body: limited.tiering([#(27_638, 2), #(20_684, 1)]))
  assert limited.the_action_set(frames:).result == 1
    as "the held tier and a tier 1 are accepted"
  assert raised_in(frames:) == [#(27_638, 2), #(52_215, 2)]
    as "the first save's tier is kept in the connection"
  assert ability_points_support.points_in(frames:) == [#(0, 1)]
    as "and its point is still spent"
}

pub fn a_gated_ability_picked_by_a_save_can_be_placed_after_the_answer_over_the_wire_test() -> Nil {
  use <- owned_test.run(10_000)
  // The Spellslinger's SpellLevel 1101 (Spell4Base 23274, level 16) is gated by AMP 196, which
  // needs 11 power in category 3's tiers 0 and 1 (178, 182 to 185).
  let gated = 23_274
  let chain = [178, 182, 183, 184, 185, 196]
  let bar =
    list.index_map(
      limited.own_bar(class_id: limited.spellslinger),
      fn(id, slot) {
        case slot {
          3 -> gated
          _ -> id
        }
      },
    )
  let state = in_world_at_level(level: 50)
  let #(state, _, frames) =
    sent(
      state:,
      body: limited.body_with(ids: bar, set: 0, tier_changes: [], amp_ids: []),
    )
  assert limited.the_action_set(frames:).result == 18
    as "the ability is locked until the AMP is picked"
  let #(_, _, frames) =
    sent(
      state:,
      body: limited.body_with(
        ids: bar,
        set: 0,
        tier_changes: [],
        amp_ids: chain,
      ),
    )
  assert list.map(frames, fn(frame) { frame.message_id })
    |> list.take(5)
    == [0x019D, 0x01A0, 0x0169, 0x01A3, 0x00B2]
    as "the answer, then the tiers, then the points, the AMPs and 0xB2, before the frames of the spells the picked AMPs start"
  let answer = limited.the_action_set(frames:)
  assert answer.result == 1
  assert list.map(answer.shortcuts, fn(shortcut) { shortcut.object_id })
    |> list.take(4)
    == list.take(bar, 4)
    as "the answer's bar holds the gated ability in slot 3"
  assert list.filter(ability_book_support.tiers_in(frames:), fn(entry) {
      entry.spell4_base_id == gated && entry.action_set_index == 0
    })
    |> list.map(fn(entry) { entry.tier })
    == [1]
    as "the 0x01A0 that follows makes the ability available in set 0"
  assert limited.amp_lists_in(frames:) == [#(0, chain)]
}
