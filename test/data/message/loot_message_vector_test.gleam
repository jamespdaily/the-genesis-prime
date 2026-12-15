//// The loot notify 0x07F2, the loot remove 0x08A1 and the pickup unit's create (0x0262 with unit
//// type 18) against the client's own readers. Expected bytes are the widths of the client's code
//// in its order (`message_support.packed`), so they owe nothing to the codec under test.
//// - `opcode.0x7f2`, reader 0x1400a4b20 (items 0x1400a4920): the owner unit id in 32 bits, the
////   parent unit id in 32 bits, the explosion bit, a 32-bit count, then per item the loot id,
////   the loot type, the item id and the amount in 32 bits each, the can-loot, requires-roll,
////   master-only and explosion bits, the roll time in 32 bits, 64 bits of random circuit data,
////   32 bits of random glyph data, the item quality id in 32 bits and a 32-bit count of master
////   loot candidates, each a 14-bit realm id and a 64-bit character id.
//// - `opcode.0x8a1`, handler 0x1405ff100, reader 0x14007ab50: one 32-bit owner unit id.
//// - `opcode.0x262`, reader 0x140096540, type 18: the unit id in 32 bits, the type in 6 bits, the
////   creature id in 18 bits, the item id and the item count in 32 bits each, the loot type in 4
////   bits, then the tail every unit type shares.
//// Each has a vector record in the fact file (`vector.opcode.0x7f2.body`, `vector.opcode.0x8a1.body`
//// and `vector.opcode.0x262.pinata`): bytes of the server's codec that the client's own reader
//// (`client_oracle.py check`) took whole, asserted below with `message_support.assert_vector`.
//// None has a recording of this server. The other bodies here are written out by hand from the
//// widths of the client's code, so the codec's own output is no part of their evidence.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/loot_item.{type LootItem, LootItem}
import genesis_prime/data/message/loot_master_entry.{
  type LootMasterEntry, LootMasterEntry,
}
import genesis_prime/data/message/loot_notify.{LootNotify}
import genesis_prime/data/message/loot_remove.{LootRemove}
import genesis_prime/data/message/unit_create_pinata.{UnitCreatePinata}
import genesis_prime/data/message/unit_create_tail
import genesis_prime/shared/unit/unit_fields
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

/// The widths of the client's item reader (0x1400a4920) in its order, with a master list of the
/// given candidates, each a realm id and a character id.
fn item_bits(item: LootItem) -> List(#(Int, Int)) {
  list.flatten([
    [
      #(32, item.loot_id),
      #(32, item.loot_type),
      #(32, item.item_id),
      #(32, item.amount),
      #(1, item.can_loot),
      #(1, item.requires_roll),
      #(1, item.master_only),
      #(1, item.explosion),
      #(32, item.roll_time_ms),
      #(64, item.circuit_random),
      #(32, item.glyph_random),
      #(32, item.item_quality_id),
      #(32, list.length(item.master_list)),
    ],
    list.flat_map(item.master_list, fn(entry) {
      [#(14, entry.realm_id), #(64, entry.character_id)]
    }),
  ])
}

/// The widths of the client's notify reader (0x1400a4b20) in its order.
fn notify_bits(message: loot_notify.LootNotify) -> List(#(Int, Int)) {
  list.flatten([
    [
      #(32, message.owner_unit_id),
      #(32, message.parent_unit_id),
      #(1, message.explosion),
      #(32, list.length(message.items)),
    ],
    list.flat_map(message.items, item_bits),
  ])
}

fn item(loot_id: Int) -> LootItem {
  LootItem(
    loot_id:,
    loot_type: 0,
    item_id: 1000 + loot_id,
    amount: 1,
    can_loot: 1,
    requires_roll: 0,
    master_only: 0,
    explosion: 0,
    roll_time_ms: 0,
    circuit_random: 0,
    glyph_random: 0,
    item_quality_id: 0,
    master_list: [],
  )
}

fn assert_notify(name: String, message: loot_notify.LootNotify) -> Nil {
  message_support.assert_codec(
    name:,
    body: message_support.packed(notify_bits(message)),
    value: message,
    encode: loot_notify.encode,
    decode: loot_notify.decode,
  )
}

pub fn loot_notify_matches_client_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // No item: the owner, the parent, the explosion bit and a count of 0, 97 bits, 13 bytes.
  assert_notify(
    "0x7f2 with no item",
    LootNotify(owner_unit_id: 77, parent_unit_id: 0, explosion: 0, items: []),
  )
  // One item and two, the explosion bit set.
  assert_notify(
    "0x7f2 with one item",
    LootNotify(owner_unit_id: 77, parent_unit_id: 12, explosion: 1, items: [
      item(5),
    ]),
  )
  assert_notify(
    "0x7f2 with two items, the second cash",
    LootNotify(
      owner_unit_id: 0xFFFFFFFF,
      parent_unit_id: 3,
      explosion: 0,
      items: [
        item(5),
        LootItem(..item(6), loot_type: 2, item_id: 0, amount: 12_345),
      ],
    ),
  )
  // A master list of two candidates: 14-bit realm id and 64-bit character id each.
  assert_notify(
    "0x7f2 with a master list",
    LootNotify(owner_unit_id: 1, parent_unit_id: 2, explosion: 0, items: [
      LootItem(..item(9), master_list: [
        LootMasterEntry(realm_id: 16_383, character_id: 0xFFFFFFFFFFFFFFFF),
        LootMasterEntry(realm_id: 1, character_id: 99),
      ]),
    ]),
  )
  // Written out byte by byte, so the order of the fields owes nothing to the helpers above:
  // owner 0x11223344, parent 0x55667788 and a count of 0, the explosion bit clear (bit 64).
  message_support.assert_codec(
    name: "0x7f2 written byte by byte",
    body: <<0x44, 0x33, 0x22, 0x11, 0x88, 0x77, 0x66, 0x55, 0, 0, 0, 0, 0>>,
    value: LootNotify(
      owner_unit_id: 0x11223344,
      parent_unit_id: 0x55667788,
      explosion: 0,
      items: [],
    ),
    encode: loot_notify.encode,
    decode: loot_notify.decode,
  )
  // A byte after the last item is left unread.
  assert loot_notify.decode(<<0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the list is left unread"
}

/// The two items of `vector.opcode.0x7f2.body`: the first has no master candidate, the second is
/// cash with two.
fn vector_item(
  loot_id: Int,
  loot_type: Int,
  master_list: List(LootMasterEntry),
) -> LootItem {
  LootItem(
    ..item(loot_id),
    loot_type:,
    amount: 5,
    requires_roll: 1,
    explosion: 1,
    roll_time_ms: 30_000,
    circuit_random: 123_456_789,
    glyph_random: 4_000_000_000,
    item_quality_id: 77,
    master_list:,
  )
}

pub fn loot_notify_vector_the_client_reader_took_whole_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_vector(
    name: "vector.opcode.0x7f2.body",
    body: message_support.hex(
      "4d0000000c000000050000000a00000000000000da0700000a00000016a60e00a0a279eb00000000000065cdbd09000000000000c000000040000000c07d0000a00000006061ea00002a9ab70e000000000050d6dc9b00000004000000feffffffffffffffffff00600c00000000000000",
    ),
    value: LootNotify(
      owner_unit_id: 77,
      parent_unit_id: 12,
      explosion: 1,
      items: [
        vector_item(5, 0, []),
        vector_item(6, 2, [
          LootMasterEntry(realm_id: 16_383, character_id: 0xFFFFFFFFFFFFFFFF),
          LootMasterEntry(realm_id: 1, character_id: 99),
        ]),
      ],
    ),
    encode: loot_notify.encode,
    decode: loot_notify.decode,
  )
}

pub fn loot_item_record_fields_round_trip_test() -> Nil {
  use <- owned_test.run(60_000)
  let unsigned = message_support.unsigned_of
  let bit = unsigned(1)
  let item = {
    use loot_id <- qcheck.bind(unsigned(32))
    use loot_type <- qcheck.bind(unsigned(32))
    use item_id <- qcheck.bind(unsigned(32))
    use amount <- qcheck.bind(unsigned(32))
    use can_loot <- qcheck.bind(bit)
    use requires_roll <- qcheck.bind(bit)
    use master_only <- qcheck.bind(bit)
    use explosion <- qcheck.bind(bit)
    use roll_time_ms <- qcheck.bind(unsigned(32))
    use circuit_random <- qcheck.bind(unsigned(64))
    use glyph_random <- qcheck.bind(unsigned(32))
    use item_quality_id <- qcheck.map(unsigned(32))
    LootItem(
      loot_id:,
      loot_type:,
      item_id:,
      amount:,
      can_loot:,
      requires_roll:,
      master_only:,
      explosion:,
      roll_time_ms:,
      circuit_random:,
      glyph_random:,
      item_quality_id:,
      master_list: [],
    )
  }
  use item <- qcheck.given(item)
  assert_notify(
    "0x7f2 with a random item",
    LootNotify(owner_unit_id: 1, parent_unit_id: 0, explosion: 0, items: [item]),
  )
}

pub fn loot_remove_matches_client_reader_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_vector(
    name: "vector.opcode.0x8a1.body",
    body: message_support.hex("4d000000"),
    value: LootRemove(owner_unit_id: 77),
    encode: loot_remove.encode,
    decode: loot_remove.decode,
  )
  // One 32-bit owner unit id, the first byte the lowest.
  message_support.assert_codec(
    name: "0x8a1 written byte by byte",
    body: <<0x78, 0x56, 0x34, 0x12>>,
    value: LootRemove(owner_unit_id: 0x12345678),
    encode: loot_remove.encode,
    decode: loot_remove.decode,
  )
  list.each([0, 1, 0xFFFFFFFF], fn(owner_unit_id) {
    message_support.assert_codec(
      name: "0x8a1 widths",
      body: message_support.packed([#(32, owner_unit_id)]),
      value: LootRemove(owner_unit_id:),
      encode: loot_remove.encode,
      decode: loot_remove.decode,
    )
  })
  assert loot_remove.encode(LootRemove(owner_unit_id: 4_294_967_296))
    == Error(bit_stream.ValueDoesNotFit(
      field: "owner_unit_id",
      bits: 32,
      value: 4_294_967_296,
    ))
    as "an owner of 33 bits does not fit the client's 32"
  assert loot_remove.decode(<<1, 0, 0, 0, 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the owner is left unread"
}

fn tail() -> unit_create_tail.UnitCreateTail {
  unit_fields.tail(
    stats: [],
    movement_commands: [],
    properties: [],
    item_visuals: [],
    faction_id: 0,
    base_faction_id: 0,
    world_object_id: 0,
    world_socket_id: 0,
    display_info_id: 0,
    outfit_info_id: 0,
    server_time_estimate_start: 0,
  )
}

pub fn unit_create_pinata_matches_client_reader_test() -> Nil {
  use <- owned_test.run(5000)
  let message =
    UnitCreatePinata(
      unit_id: 4242,
      creature_id: 262_143,
      item_id: 1234,
      item_count: 3,
      loot_type: 15,
      tail: tail(),
    )
  // The client's reader (0x140096540) takes the unit id in 32 bits, the type 18 in 6, the creature
  // id in 18, the item id and the count in 32 each and the loot type in 4, then the shared tail.
  let expected =
    bit_stream.new_writer()
    |> bit_stream.write_unsigned("unit_id", 4242, 32)
    |> bit_stream.write_unsigned("unit_type", 18, 6)
    |> bit_stream.write_unsigned("creature_id", 262_143, 18)
    |> bit_stream.write_unsigned("item_id", 1234, 32)
    |> bit_stream.write_unsigned("item_count", 3, 32)
    |> bit_stream.write_unsigned("loot_type", 15, 4)
    |> unit_create_tail.write(tail())
    |> bit_stream.finish
  let assert Ok(body) = expected as "the expected bytes are written"
  message_support.assert_codec(
    name: "0x262 type 18",
    body:,
    value: message,
    encode: unit_create_pinata.encode,
    decode: unit_create_pinata.decode,
  )
  message_support.assert_vector(
    name: "vector.opcode.0x262.pinata",
    body: message_support.hex(
      "92100000d2ffffd2040000030000000f000000000000000000000000000000000000000000000000000000002000000000000000000020000000000000000000000000",
    ),
    value: message,
    encode: unit_create_pinata.encode,
    decode: unit_create_pinata.decode,
  )
  // The type is 18 and no other value is the pinata: a body with type 4 is not one.
  let assert Ok(type_4) =
    bit_stream.new_writer()
    |> bit_stream.write_unsigned("unit_id", 4242, 32)
    |> bit_stream.write_unsigned("unit_type", 4, 6)
    |> bit_stream.write_unsigned("creature_id", 1, 18)
    |> bit_stream.write_unsigned("item_id", 1234, 32)
    |> bit_stream.write_unsigned("item_count", 3, 32)
    |> bit_stream.write_unsigned("loot_type", 15, 4)
    |> unit_create_tail.write(tail())
    |> bit_stream.finish
    as "the type 4 body is written"
  assert unit_create_pinata.decode(type_4)
    == Error(bit_stream.UnexpectedValue(field: "unit_type", value: 4))
    as "a type 4 body is no pinata"
}
