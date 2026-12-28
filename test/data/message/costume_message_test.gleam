//// The costume messages against the client's own layouts. Expected bytes are hand-packed from the
//// widths the fact file's records state (`opcode.0xd8`, `opcode.0xd9`, `opcode.0x255`,
//// `opcode.0x256`, `opcode.0x257`, `opcode.0x259`, `opcode.0x25a`, `opcode.0x38b`,
//// `opcode.0x90f`), so they owe nothing to the codec under test.

import genesis_prime/data/message/code_enum_costume_save_result as save_result
import genesis_prime/data/message/code_enum_costume_unlock_result as look_result
import genesis_prime/data/message/costume_changed.{CostumeChanged}
import genesis_prime/data/message/costume_entry.{type CostumeEntry, CostumeEntry}
import genesis_prime/data/message/costume_list.{CostumeList}
import genesis_prime/data/message/costume_look_forget_request.{
  CostumeLookForgetRequest,
}
import genesis_prime/data/message/costume_look_list.{CostumeLookList}
import genesis_prime/data/message/costume_look_result.{CostumeLookResult}
import genesis_prime/data/message/costume_look_unlock_request.{
  CostumeLookUnlockRequest,
}
import genesis_prime/data/message/costume_piece.{CostumePiece}
import genesis_prime/data/message/costume_save_request.{CostumeSaveRequest}
import genesis_prime/data/message/costume_save_result.{CostumeSaveResult}
import genesis_prime/data/message/costume_wear_request.{CostumeWearRequest}
import genesis_prime/data/message/item_place.{ItemPlace}
import gleam/list
import support/message_support
import tools/owned_test

/// The bits of one costume of the server's: index, mask, kind, seven items and seven dyes.
fn entry_bits(entry entry: CostumeEntry) -> List(#(Int, Int)) {
  [
    #(32, entry.index),
    #(32, entry.shown_slots),
    #(2, entry.kind),
    #(32, entry.item_chest),
    #(32, entry.item_legs),
    #(32, entry.item_head),
    #(32, entry.item_shoulder),
    #(32, entry.item_feet),
    #(32, entry.item_hands),
    #(32, entry.item_weapon),
    #(32, entry.dye_chest),
    #(32, entry.dye_legs),
    #(32, entry.dye_head),
    #(32, entry.dye_shoulder),
    #(32, entry.dye_feet),
    #(32, entry.dye_hands),
    #(32, entry.dye_weapon),
  ]
}

fn width(bits bits: List(#(Int, Int))) -> Int {
  list.fold(bits, 0, fn(total, value) { total + value.0 })
}

pub fn each_costume_message_has_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x255: index, kind, the mannequin's decor id, seven pieces of an 18-bit item and three
  // dyes, the mask and the service token bit.
  let piece = fn(item2_id) { [#(18, item2_id), #(32, 0), #(32, 0), #(32, 0)] }
  let save =
    list.flatten([
      [#(32, 3), #(2, 0), #(64, 0x0102030405060708)],
      piece(81_359),
      piece(81_344),
      piece(0),
      piece(81_381),
      piece(81_345),
      piece(81_380),
      piece(81_346),
      [#(32, 0xFFFFFFFB), #(1, 1)],
    ])
  assert width(save) == 929 as "0x255 is 929 bits"
  let worn = fn(item2_id) { CostumePiece(item2_id, 0, 0, 0) }
  message_support.assert_codec(
    name: "0x255",
    body: message_support.packed(save),
    value: CostumeSaveRequest(
      index: 3,
      kind: 0,
      mannequin_decor_id: 0x0102030405060708,
      chest: worn(81_359),
      legs: worn(81_344),
      head: worn(0),
      shoulder: worn(81_381),
      feet: worn(81_345),
      hands: worn(81_380),
      weapon: worn(81_346),
      shown_slots: 0xFFFFFFFB,
      service_token: 1,
    ),
    encode: costume_save_request.encode,
    decode: costume_save_request.decode,
  )
  let entry =
    CostumeEntry(
      index: 3,
      shown_slots: 0xFFFFFFFB,
      kind: 0,
      item_chest: 81_359,
      item_legs: 81_344,
      item_head: 0,
      item_shoulder: 81_381,
      item_feet: 81_345,
      item_hands: 81_380,
      item_weapon: 81_346,
      dye_chest: 1,
      dye_legs: 2,
      dye_head: 3,
      dye_shoulder: 4,
      dye_feet: 5,
      dye_hands: 6,
      dye_weapon: 7,
    )
  assert width(entry_bits(entry:)) == 514 as "0xd8 is 514 bits"
  message_support.assert_codec(
    name: "0xD8",
    body: message_support.packed(entry_bits(entry:)),
    value: CostumeChanged(costume: entry),
    encode: costume_changed.encode,
    decode: costume_changed.decode,
  )
  let second = CostumeEntry(..entry, index: 0, shown_slots: 0xFFFFFFFF)
  message_support.assert_codec(
    name: "0xD9",
    body: message_support.counted(count_bits: 32, entries: [
      entry_bits(entry:),
      entry_bits(entry: second),
    ]),
    value: CostumeList(costumes: [entry, second]),
    encode: costume_list.encode,
    decode: costume_list.decode,
  )
  // -1 (no costume) is all 32 bits set.
  message_support.assert_codec(
    name: "0x256",
    body: message_support.packed([#(32, 0xFFFFFFFF)]),
    value: CostumeWearRequest(index: 0xFFFFFFFF),
    encode: costume_wear_request.encode,
    decode: costume_wear_request.decode,
  )
  message_support.assert_codec(
    name: "0x257",
    body: message_support.packed([#(32, 3), #(2, 0), #(4, 9)]),
    value: CostumeSaveResult(
      index: 3,
      kind: 0,
      result: save_result.DyeNotUnlocked,
    ),
    encode: costume_save_result.encode,
    decode: costume_save_result.decode,
  )
  message_support.assert_codec(
    name: "0x259",
    body: message_support.packed([#(18, 81_359), #(32, 4)]),
    value: CostumeLookResult(
      item2_id: 81_359,
      result: look_result.ForgetItemSuccess,
    ),
    encode: costume_look_result.encode,
    decode: costume_look_result.decode,
  )
  message_support.assert_codec(
    name: "0x25A",
    body: message_support.counted(count_bits: 32, entries: [
      [#(32, 81_359)],
      [#(32, 81_344)],
    ]),
    value: CostumeLookList(item2_ids: [81_359, 81_344]),
    encode: costume_look_list.encode,
    decode: costume_look_list.decode,
  )
  message_support.assert_codec(
    name: "0x38B",
    body: message_support.packed([#(18, 81_359)]),
    value: CostumeLookForgetRequest(item2_id: 81_359),
    encode: costume_look_forget_request.encode,
    decode: costume_look_forget_request.decode,
  )
  message_support.assert_codec(
    name: "0x90F",
    body: message_support.packed([#(9, 1), #(32, 4)]),
    value: CostumeLookUnlockRequest(place: ItemPlace(location: 1, bag_index: 4)),
    encode: costume_look_unlock_request.encode,
    decode: costume_look_unlock_request.decode,
  )
}
