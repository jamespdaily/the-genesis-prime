//// What the character builds at the map's answer to its join, and what it keeps through it
//// (genesis_prime/character/world_entry `joined`; Design 4.2, 4.6 "Entry in time"). Expected values
//// come from these places.
//// - Design 4.6: the block's frames carry the time of the input that builds them (`items_sent
////   now_unix_ms`), so the block is built at the map's answer and not before the join.
//// - `opcode.0x111.time_left`: an item that runs out is sent with the milliseconds from the
////   entry to its moment.
//// - Design 4.2, 4.3: the barrier a map change leaves is carried to the new unit, which is made
////   with the revisions the character holds, so every wait on the unit that left is met at the
////   join and what it held goes out right after the unit's burst (the 7a1 review: call
////   `reattached` at `joined`); the character is attached to the new unit from the answer on.

import character/world_entry_support
import genesis_prime/character/barrier.{Barrier}
import genesis_prime/character/character
import genesis_prime/character/character_out.{ToLink}
import genesis_prime/character/character_rule
import genesis_prime/character/world_entry
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{Now}
import genesis_prime/shared/unit/copy
import gleam/list
import gleam/option.{None, Some}
import shared/item/item_expiry_support
import support/character_tables
import support/connection_rule_support as support
import tools/owned_test

pub fn the_character_builds_the_block_at_the_answers_time_test() -> Nil {
  use <- owned_test.run(20_000)
  let character =
    world_entry_support.character(class: 4, faction: 167, level: 1)
  let begun =
    support.unix_ms_of_filetime(filetime: world_entry_support.filetime)
  let items = [
    item_expiry_support.held(
      guid: 21,
      item2: item_expiry_support.single,
      location: 1,
      bag_index: 0,
      count: 1,
      expires_at_unix_ms: Some(begun + 40_000),
    ),
  ]
  // The same join answered at two times: 10 seconds apart (a FILETIME counts 100 ns).
  let rows = [
    #(world_entry_support.now(), 40_000, "answered at the time the entry began"),
    #(
      Now(
        ..world_entry_support.now(),
        filetime: world_entry_support.filetime + 100_000_000,
      ),
      30_000,
      "answered 10 seconds later: the item has 10 seconds less",
    ),
  ]
  list.each(rows, fn(row) {
    let #(now, left, reason) = row
    let assert world_entry.InTheWorld(block:, ..) =
      world_entry_support.answered_at(
        tables: character_tables.shared(),
        character:,
        items: list.append(world_entry_support.novice_items(character:), items),
        quests: [],
        now:,
      )
    let sent =
      world_entry_support.items_added(frames: block)
      |> list.filter(fn(added) { added.held_item.item.item_guid == 21 })
    assert list.map(sent, fn(added) { added.held_item.item.time_left_ms })
      == [left]
      as reason
    let assert [first, ..] = block
    assert first.message_id == 0x092C
      as "the block starts with the reward properties, right after 0x19B"
  })
}

pub fn a_frame_held_at_a_level_wait_is_released_when_the_new_unit_is_attached_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, played, entered) =
    world_entry_support.entering_played(class_id: 4, level: 1)
  let held = Frame(message_id: 0x035C, body: <<1>>)
  let rows = [
    // #(barrier, outs the attach writes, reason)
    #(
      Barrier(..played.barrier, level_wait: Some(3), held: [held]),
      [ToLink(link_message.Frames(frames: [held]))],
      "a frame held at a level wait of the unit that left is written after the burst",
    ),
    #(
      Barrier(
        ..played.barrier,
        unsettled: Some(
          barrier.Unsettled(
            seq: 7,
            waiting: [
              barrier.Wait(kind: copy.BarsKind, revision: 2, before: [held]),
            ],
            frames: [],
          ),
        ),
      ),
      [
        ToLink(link_message.Frames(frames: [held])),
        ToLink(link_message.Settled(seq: 7, frames: [])),
      ],
      "an intent unsettled at the old unit is settled, and the frames of the copy it lost go first",
    ),
    #(played.barrier, [], "a barrier with no wait"),
  ]
  list.each(rows, fn(row) {
    let #(carried, written, reason) = row
    let assert world_entry.InTheWorld(character: joined, placement:, ..) =
      world_entry_support.rejoined_answer(
        character: character.State(..played, barrier: carried),
        entered:,
      )
    assert joined.unit == placement.address
      as "the character is attached to the new unit from the answer"
    assert joined.unit != entered.address
      as "and no longer to the unit that left"
    assert joined.barrier == carried
      as "the join carries the barrier of the unit that left through the answer"
    let #(attached, outs) = character_rule.attached(state: joined)
    assert outs == written as reason
    assert attached.barrier.sent == carried.sent
      as "the new unit is made with the revisions the character holds"
    assert attached.barrier.level_wait == None
      as "no wait is left on the unit that left"
  })
}
