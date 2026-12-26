//// The messages of housing decor against the client's readers and writers. Expected
//// values come from these places.
//// - `opcode.0x4de.decor_entry`: one decor in wire order, 700 bits: the realm in 14 bits, the
////   residence id and the decor id in 64 each, the decor type, the mannequin word, the two hook
////   words and the plot index in 32 each, the scale, the three of the position and the four of
////   the rotation as 32-bit floats, the HousingDecorInfo id and the active prop's unit id in 32,
////   the parent decor id in 64 and the colour shift id in 14.
//// - `opcode.0x4de`: a 32-bit count, a 32-bit count of the messages that follow, the decor.
//// - `opcode.0x50b`: the operation in 3 bits, a 32-bit count, the decor, then one bit for each.
//// - `opcode.0x4e7`: the item's GUID in 64 bits.
//// - `opcode.0x53c`: the residence realm in 14 bits, its id in 64, then 1 bit for on.
//// - `opcode.0x4ec`: the residence realm in 14 bits, its id in 64.
//// - `opcode.0x4e6`: the realm in 14 bits, the residence id and the decor id in 64 each, the
////   HousingDecorInfo id in 32, the state in 3 and seven floats.
//// A float is held as its 32 bits, so the values below are IEEE 754 single patterns.

import genesis_prime/data/message/client_message
import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/message/housing_decor.{HousingDecor}
import genesis_prime/data/message/housing_decor_crate_all.{HousingDecorCrateAll}
import genesis_prime/data/message/housing_decor_item_use.{HousingDecorItemUse}
import genesis_prime/data/message/housing_decor_prop_report.{
  HousingDecorPropReport,
}
import genesis_prime/data/message/housing_decor_update.{HousingDecorUpdate}
import genesis_prime/data/message/housing_edit_mode.{HousingEditMode}
import gleam/list
import support/message_support
import tools/owned_test

const bits_of_an_entry = 700

/// An entry of which every field differs from the others and from another `base`, so a swap of
/// two fields shows.
fn entry(base base: Int) -> DecorEntry {
  DecorEntry(
    residence_realm: 100 + base,
    residence_id: 0x8000000000000000 + base,
    decor_id: 0x2000000000000000 + base,
    decor_type: 0x80000000 + base,
    mannequin_word: 0x11000000 + base,
    hook_index: 0x12000000 + base,
    second_hook_choice: 0x13000000 + base,
    plot_index: 0x7fffffff,
    scale: 0x3FC00000,
    position_x: 0x42C80000 + base,
    position_y: 0xC0000000 + base,
    position_z: 0x40490FDB,
    rotation_x: 0x3E800000,
    rotation_y: 0x3F000000,
    rotation_z: 0x3F400000,
    rotation_w: 0x3F800000,
    housing_decor_info_id: 0x14000000 + base,
    active_prop_unit_id: 0x15000000 + base,
    parent_decor_id: 0x3000000000000000 + base,
    color_shift_id: 16_000 + base,
  )
}

/// The widths and values of an entry in the client's order.
fn entry_bits(entry entry: DecorEntry) -> List(#(Int, Int)) {
  [
    #(14, entry.residence_realm),
    #(64, entry.residence_id),
    #(64, entry.decor_id),
    #(32, entry.decor_type),
    #(32, entry.mannequin_word),
    #(32, entry.hook_index),
    #(32, entry.second_hook_choice),
    #(32, entry.plot_index),
    #(32, entry.scale),
    #(32, entry.position_x),
    #(32, entry.position_y),
    #(32, entry.position_z),
    #(32, entry.rotation_x),
    #(32, entry.rotation_y),
    #(32, entry.rotation_z),
    #(32, entry.rotation_w),
    #(32, entry.housing_decor_info_id),
    #(32, entry.active_prop_unit_id),
    #(64, entry.parent_decor_id),
    #(14, entry.color_shift_id),
  ]
}

pub fn the_decor_messages_read_and_write_the_clients_layout_test() {
  use <- owned_test.run(10_000)
  let first = entry(base: 1)
  let second = entry(base: 2)
  assert list.fold(entry_bits(first), 0, fn(total, field) { total + field.0 })
    == bits_of_an_entry
    as "one decor is 700 bits"

  // 0x04DE: the count, the messages that follow, the decor.
  message_support.assert_codec(
    name: "0x04de with two decor",
    body: message_support.packed(
      list.flatten([
        [#(32, 2), #(32, 1)],
        entry_bits(first),
        entry_bits(second),
      ]),
    ),
    value: HousingDecor(messages_remaining: 1, decor: [first, second]),
    encode: housing_decor.encode,
    decode: housing_decor.decode,
  )

  // 0x050B: the operation, the count, the decor, and after every entry the token bits.
  message_support.assert_codec(
    name: "0x050b with two decor, the second paid with a token",
    body: message_support.packed(
      list.flatten([
        [#(3, 0), #(32, 2)],
        entry_bits(first),
        entry_bits(second),
        [#(1, 0), #(1, 1)],
      ]),
    ),
    value: HousingDecorUpdate(
      operation: 0,
      entries: [first, second],
      pay_with_tokens: [0, 1],
    ),
    encode: housing_decor_update.encode,
    decode: housing_decor_update.decode,
  )

  // 0x04E7: the item's GUID, in 64 bits.
  message_support.assert_codec(
    name: "0x04e7 with a GUID above 32 bits",
    body: message_support.packed([#(64, 0x0123456789ABCDEF)]),
    value: HousingDecorItemUse(item_guid: 0x0123456789ABCDEF),
    encode: housing_decor_item_use.encode,
    decode: housing_decor_item_use.decode,
  )
}

pub fn a_count_larger_than_the_frame_is_refused_test() {
  use <- owned_test.run(10_000)
  let held = entry(base: 1)
  let update = fn(count) {
    client_message.decode(
      message_id: housing_decor_update.message_id,
      body: message_support.packed(
        list.flatten([
          [#(3, 2), #(32, count)],
          entry_bits(held),
          [#(1, 0)],
        ]),
      ),
    )
  }
  // The count the frame holds reads.
  assert update(1)
    == Ok(
      client_message.HousingDecorUpdate(
        HousingDecorUpdate(operation: 2, entries: [held], pay_with_tokens: [0]),
      ),
    )
  let assert Error(_) = update(2) as "a second entry the frame does not hold"
  let assert Error(_) = update(0xFFFFFFFF)
    as "a count no frame holds is refused before the entries are read"
  let assert Error(_) =
    housing_decor.decode(
      message_support.packed(
        list.flatten([[#(32, 0xFFFFFFFF), #(32, 0)], entry_bits(held)]),
      ),
    )
    as "the server's own message is held to the same"
}

pub fn the_edit_mode_crate_all_and_prop_report_messages_read_test() {
  use <- owned_test.run(10_000)
  list.each([0, 1], fn(on) {
    message_support.assert_codec(
      name: "0x053c",
      body: message_support.packed([
        #(14, 16_001),
        #(64, 0x8000000000000009),
        #(1, on),
      ]),
      value: HousingEditMode(
        residence_realm: 16_001,
        residence_id: 0x8000000000000009,
        enabled: on,
      ),
      encode: housing_edit_mode.encode,
      decode: housing_edit_mode.decode,
    )
  })
  message_support.assert_codec(
    name: "0x04ec",
    body: message_support.packed([#(14, 3), #(64, 0x0123456789ABCDEF)]),
    value: HousingDecorCrateAll(
      residence_realm: 3,
      residence_id: 0x0123456789ABCDEF,
    ),
    encode: housing_decor_crate_all.encode,
    decode: housing_decor_crate_all.decode,
  )
  let report = [
    #(14, 3),
    #(64, 9),
    #(64, 0x8000000000000009),
    #(32, 27),
    #(3, 2),
    #(32, 0x3F800000),
    #(32, 0x40000000),
    #(32, 0x40400000),
    #(32, 0x40800000),
    #(32, 0x40A00000),
    #(32, 0x40C00000),
    #(32, 0x40E00000),
  ]
  message_support.assert_codec(
    name: "0x04e6",
    body: message_support.packed(report),
    value: HousingDecorPropReport(
      residence_realm: 3,
      residence_id: 9,
      decor_id: 0x8000000000000009,
      housing_decor_info_id: 27,
      state: 2,
      position_x: 0x3F800000,
      position_y: 0x40000000,
      position_z: 0x40400000,
      rotation_x: 0x40800000,
      rotation_y: 0x40A00000,
      rotation_z: 0x40C00000,
      rotation_w: 0x40E00000,
    ),
    encode: housing_decor_prop_report.encode,
    decode: housing_decor_prop_report.decode,
  )
  let assert Ok(_) =
    client_message.decode(
      message_id: housing_decor_prop_report.message_id,
      body: message_support.packed(report),
    )
  let assert Error(_) =
    client_message.decode(
      message_id: housing_decor_prop_report.message_id,
      body: message_support.packed(list.take(report, 11)),
    )
    as "a report cut short"
}
