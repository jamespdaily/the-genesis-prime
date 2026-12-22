//// An action set unlock item on the whole server: a bot holding two copies of Item2 41263 uses
//// one and then the other, and logs in again. Expected values come from these places.
//// - Item2 41263 (one charge) casts Spell4 67740 (castTime 0), whose one type 20 row,
////   Spell4Effects 170048, names action set 1 (`Item2.action_set_unlock`), and whose caster
////   prerequisite 36092 asks that set 1 is not open.
//// - `opcode.0x19d`: one 0x019D for set 1, bit 0 of its value set and result 1, written once the
////   store has saved the spend and the set in one commit; an entry sends one for each open set.
//// - The inventory frame of the removed item (0x148) comes with the press; result 151 refuses the
////   second copy before it costs or spends anything.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/action_set
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/item_use
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import shared/item/item_charge_support
import support/action_set_wire_support.{Holder}
import support/game_wire_support
import support/login_support
import tools/owned_test

/// The set and bit 0 of each 0x019D.
fn sets(frames frames: List(Frame)) -> List(#(Int, Int)) {
  bot_frames.decoded(frames, action_set.message_id, action_set.decode)
  |> list.map(fn(set) {
    #(set.action_set_index, int.bitwise_and(set.unlocked, 1))
  })
}

// Whole server: the unlock item, a new item flow: the press's one store request that spends the item and opens the set, the 0x019D, the refusal of a second copy and the entry's burst after a relog need a real connection and a real database
pub fn a_used_unlock_item_opens_the_set_now_and_after_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let holder = action_set_wire_support.entered_holder()
  let Holder(time:, started:, pool:, game:, character:, burst:, ..) = holder
  assert sets(frames: burst) == [#(0, 1)] as "only set 0 is open at first"
  // The first copy.
  let #(first, have) = action_set_wire_support.use_first_copy(holder:)
  assert sets(frames: first) == [#(1, 1)] as "one 0x019D, set 1 unlocked"
  assert list.any(first, fn(frame) { frame.message_id == 0x0148 })
    as "the inventory frame tells the item removed"
  assert item_charge_support.bag_slots_of(
      pool:,
      character:,
      item2_id: action_set_wire_support.unlock_item,
    )
    == [1]
    as "the first copy is gone from the store"
  // The second copy.
  game_client.send_world(
    game:,
    message_id: item_use.message_id,
    body: item_charge_support.bag_use_body(client_cast_id: 2, bag_index: 1),
  )
  let #(second, _) = game_wire_support.read_settled(time:, game:, have:)
  let assert [refused] =
    bot_frames.decoded(second, 0x07FC, spell_cast_refused.decode)
    as "the press is refused"
  assert cast_result.to_value(refused.result) == 151
    as "by the spell's caster prerequisite"
  assert sets(frames: second) == [] as "no second 0x019D"
  assert item_charge_support.bag_slots_of(
      pool:,
      character:,
      item2_id: action_set_wire_support.unlock_item,
    )
    == [1]
    as "the second copy is kept"
  // The client leaves, and the next login is told both sets.
  let reentry = action_set_wire_support.relog(holder:)
  assert sets(frames: reentry) == [#(0, 1), #(1, 1)]
  login_support.stop(started)
}
