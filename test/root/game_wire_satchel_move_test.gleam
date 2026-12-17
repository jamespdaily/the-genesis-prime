//// The moves of crafting material between the bags and the supply satchel on the whole server: a
//// real connection, listener and store play a character holding a stack of 100 Omni-Plasm, which
//// sends the client's 0x012A to move 40 into the satchel and the 0x0184 to move 10 out onto the
//// stack, and finds the items and the count after a relog. Expected values come from these
//// places.
//// - `opcode.0x12a` and `opcode.0x184`, with the senders `0x140419ef0` and `0x14041a050`: a move
////   in is an item's guid (64 bits) and a count (32 bits); a move out is a material id (14
////   bits), a count (32 bits) and a place, a 9-bit location then a 32-bit bag index. The bodies
////   are laid out by `message_support.packed` from those widths.
//// - Item2 14781 is the item of TradeskillMaterial 11 (`satchel_move_test`).
//// - `opcode.0x17f` and `opcode.0x199`: the stack's new count and the satchel's new count, each
////   decoded by the codec the client's reader widths give. The reason 14 is a marked guess.
//// - `opcode.0x25e`: the next login's burst holds the 512 counts of the satchel, 16 bits each.
//// A move is answered after its save: the 0x017F comes before the 0x0199, and no 0x0199 is
//// written for the burst of an entry whose satchel is empty.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import bots/item_bot
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/message/player_character_state
import genesis_prime/data/message/supply_satchel_update
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import support/driven_time
import support/game_wire_support.{await_settled, new_player_at_level, send_play}
import support/login_support
import support/message_support
import tools/owned_test

const omni_plasm = 14_781

const material = 11

const move_in_id = 0x012A

const move_out_id = 0x0184

fn ids(frames frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

/// The index of the first frame of the message in the frames.
fn position(frames frames: List(Frame), message_id message_id: Int) -> Int {
  let assert Ok(#(_, index)) =
    list.index_map(ids(frames:), fn(id, index) { #(id, index) })
    |> list.find(fn(pair) { pair.0 == message_id })
    as "the frame was written"
  index
}

// Whole server: the moves of crafting material between the bags and the supply satchel: no layer below holds the socket, the store's one statement for the items and the count, and the relog together
pub fn a_player_moves_a_material_in_and_out_and_the_frames_follow_the_save_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  let assert Ok(_) =
    pog.query(
      "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 0, 100, 0)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(omni_plasm))
    |> pog.execute(pool)
    as "the stack was stored"
  send_play(game:, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  assert !list.contains(ids(frames: entry), supply_satchel_update.message_id)
    as "an entry sends the satchel in its 0x025E, not a 0x0199"
  let assert Ok(stack) =
    list.find(item_bot.answer_in(frames: entry).added, fn(held) {
      held.item.item_id == omni_plasm
    })
    as "the entry shows the stack"
  let stack = stack.item
  assert stack.stack_count == 100
  // 40 of the 100 go into the satchel.
  game_client.send_world(
    game:,
    message_id: move_in_id,
    body: message_support.packed([#(64, stack.item_guid), #(32, 40)]),
  )
  let #(moved_in, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the move in's 0x0199",
      found: fn(frames) {
        list.contains(ids(frames:), supply_satchel_update.message_id)
      },
    )
  let assert [lowered] =
    bot_frames.decoded(
      moved_in,
      item_count_changed.message_id,
      item_count_changed.decode,
    )
    as "one 0x017F: the stack keeps part of its count"
  assert #(lowered.item_guid, lowered.count) == #(stack.item_guid, 60)
  let assert [raised] =
    bot_frames.decoded(
      moved_in,
      supply_satchel_update.message_id,
      supply_satchel_update.decode,
    )
    as "one 0x0199: the satchel's count of the material"
  assert #(raised.material_id, raised.stack_count) == #(material, 40)
  assert position(frames: moved_in, message_id: item_count_changed.message_id)
    < position(frames: moved_in, message_id: supply_satchel_update.message_id)
    as "the item frame comes before the satchel's, both after the save"
  // 10 come out onto the stack in the bags' slot 0.
  game_client.send_world(
    game:,
    message_id: move_out_id,
    body: message_support.packed([
      #(14, material),
      #(32, 10),
      #(9, 1),
      #(32, 0),
    ]),
  )
  let #(moved_out, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the move out's 0x0199",
      found: fn(frames) {
        list.contains(ids(frames:), supply_satchel_update.message_id)
      },
    )
  let assert [grown] =
    bot_frames.decoded(
      moved_out,
      item_count_changed.message_id,
      item_count_changed.decode,
    )
    as "one 0x017F: the stack takes the material"
  assert #(grown.item_guid, grown.count) == #(stack.item_guid, 70)
  let assert [lowered_count] =
    bot_frames.decoded(
      moved_out,
      supply_satchel_update.message_id,
      supply_satchel_update.decode,
    )
    as "one 0x0199"
  assert #(lowered_count.material_id, lowered_count.stack_count)
    == #(material, 30)
  // The next login finds both.
  let #(second_entry, _) =
    game_client.camp_and_play(game:, have:, character_id: character)
  let assert [state_frame] =
    list.filter(second_entry, fn(frame) { frame.message_id == 0x025E })
    as "the entry sends one 0x025E"
  let assert Ok(state) = player_character_state.decode(state_frame.body)
  let assert <<_:bytes-size(22), count:unsigned-little-size(16), _:bytes>> =
    state.supply_satchel_counts
  assert count == 30 as "the saved count of material 11 is in the 0x025E"
  let assert Ok(held) =
    list.find(item_bot.answer_in(frames: second_entry).added, fn(held) {
      held.item.item_id == omni_plasm
    })
    as "the stack is held after the relog"
  assert held.item.stack_count == 70
  game_client.close(game:)
  login_support.stop(started)
}
