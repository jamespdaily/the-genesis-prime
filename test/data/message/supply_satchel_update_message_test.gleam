//// The supply satchel's update 0x0199 against the client's own reader. Expected values come from
//// these places.
//// - `opcode.0x199`, reader 0x14008ddc0, handler 0x1403c0d70: the material index in 14 bits, then
////   the count the material holds now in 16 bits; 30 bits, 4 bytes. The record is registered with
////   size 8 (0x14006c290), which is the size of the client's own structure, not of the body.
//// - The handler raises the client's loot toast from the rise of the count, so the server sends
////   one update for each material whose count changed and nothing for one that did not.
//// No recording of this server or retail capture holds a 0x0199 (the server has never sent one,
//// and the fact file's `vector.opcode.*` records name none), so the bytes below are the widths of
//// the client's reader in its order (`message_support.packed`) and one body written byte by byte.

import genesis_prime/character/character_frame
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/store/store.{MaterialChange}
import qcheck
import support/message_support
import tools/owned_test

const largest_14_bit_value = 16_383

const largest_16_bit_value = 65_535

pub fn an_update_is_material_fourteen_bits_then_count_sixteen_bits_test() -> Nil {
  use <- owned_test.run(5000)
  // Written byte by byte: material 1 is bit 0, count 7 starts at bit 14: 1 + 7 * 16384 = 0x1C001,
  // so the bytes are 01 C0 01 00.
  assert character_frame.supply_satchel_update_frame(
      material_id: 1,
      stack_count: 7,
    )
    == Frame(message_id: 0x0199, body: <<0x01, 0xC0, 0x01, 0x00>>)
    as "opcode.0x199: material 1 in 14 bits, then count 7 in 16 bits"
  // Both fields at their largest: all 30 bits set, the last byte padded with zero bits.
  assert character_frame.supply_satchel_update_frame(
      material_id: largest_14_bit_value,
      stack_count: largest_16_bit_value,
    )
    == Frame(message_id: 0x0199, body: <<0xFF, 0xFF, 0xFF, 0x3F>>)
    as "opcode.0x199: 14 and 16 bits of ones are 30 bits"
  // Any material and count, in the widths of the reader.
  let material_id =
    qcheck.from_weighted_generators(
      #(6, qcheck.bounded_int(from: 0, to: largest_14_bit_value)),
      [#(1, qcheck.return(0)), #(1, qcheck.return(largest_14_bit_value))],
    )
  let stack_count =
    qcheck.from_weighted_generators(
      #(6, qcheck.bounded_int(from: 0, to: largest_16_bit_value)),
      [#(1, qcheck.return(0)), #(1, qcheck.return(largest_16_bit_value))],
    )
  use #(material_id, stack_count) <- qcheck.given(qcheck.tuple2(
    material_id,
    stack_count,
  ))
  assert character_frame.supply_satchel_update_frame(material_id:, stack_count:)
    == Frame(
      message_id: 0x0199,
      body: message_support.packed([#(14, material_id), #(16, stack_count)]),
    )
    as "opcode.0x199: the widths of the reader, in its order"
}

pub fn one_update_is_sent_for_each_changed_material_test() -> Nil {
  use <- owned_test.run(5000)
  let changes = [
    MaterialChange(material_id: 1, held: 3, after: 5),
    MaterialChange(material_id: 4, held: 9, after: 9),
    MaterialChange(material_id: 11, held: 0, after: 250),
  ]
  assert character_frame.supply_satchel_frames(changes:)
    == [
      character_frame.supply_satchel_update_frame(
        material_id: 1,
        stack_count: 5,
      ),
      character_frame.supply_satchel_update_frame(
        material_id: 11,
        stack_count: 250,
      ),
    ]
    as "opcode.0x199: the count after, one frame for each material that changed, in order"
  assert character_frame.supply_satchel_frames(changes: []) == []
    as "no change sends nothing"
  assert character_frame.supply_satchel_frames(changes: [
      MaterialChange(material_id: 4, held: 9, after: 9),
    ])
    == []
    as "opcode.0x1403c0d70: a count that did not rise raises no toast, so none is sent"
}
