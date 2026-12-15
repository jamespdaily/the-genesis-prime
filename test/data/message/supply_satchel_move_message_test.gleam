//// The codec of the two supply satchel moves the client sends: 0x012A, which moves a stack of
//// crafting material from the bags into the satchel, and 0x0184, which moves material out of it.
//// Expected bytes are laid out by `message_support.packed` from the widths the client's own
//// writers give, not from the codec under test.
//// - `opcode.0x12a`, writer `0x140082d90`: the item's guid in 64 bits, then a count in 32 bits.
//// - `opcode.0x184`, writer `0x140087bc0`: the TradeskillMaterial id cut to 14 bits, a count in
////   32 bits, then the destination place written by `0x1400a8c80`, a location in 9 bits and a
////   bag index in 32 bits: 87 bits, which fill 11 bytes.
//// - A body the client's reader would refuse ends the connection: a run of bytes that ends inside
////   a field is a malformed body of the message the number names (`client_message.decode`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/client_message
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/supply_satchel_move_in.{SupplySatchelMoveIn}
import genesis_prime/data/message/supply_satchel_move_out.{SupplySatchelMoveOut}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import support/message_support
import tools/owned_test

fn move_in_body(item_guid item_guid: Int, count count: Int) -> BitArray {
  message_support.packed([#(64, item_guid), #(32, count)])
}

fn move_out_body(
  material_id material_id: Int,
  count count: Int,
  location location: Int,
  bag_index bag_index: Int,
) -> BitArray {
  message_support.packed([
    #(14, material_id),
    #(32, count),
    #(9, location),
    #(32, bag_index),
  ])
}

pub fn a_move_in_decodes_guid_sixty_four_bits_and_amount_thirty_two_bits_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("an ordinary stack", 0x0102_0304_0506_0708, 0x0A0B_0C0D),
      #("the largest guid and count", 0xFFFF_FFFF_FFFF_FFFF, 0xFFFF_FFFF),
      #("the smallest of both", 1, 1),
    ],
    fn(row) {
      let #(name, item_guid, count) = row
      let body = move_in_body(item_guid:, count:)
      assert bit_array.byte_size(body) == 12
        as { name <> ": 64 + 32 bits fill 12 bytes on the wire" }
      message_support.assert_codec(
        name:,
        body:,
        value: SupplySatchelMoveIn(item_guid:, count:),
        encode: supply_satchel_move_in.encode,
        decode: supply_satchel_move_in.decode,
      )
      assert result.map(
          client_message.decode(message_id: 0x012A, body:),
          client_message.name,
        )
        == Ok("supply_satchel_move_in")
        as { name <> ": the number 0x012A names the move in" }
    },
  )
  assert supply_satchel_move_in.message_id == 0x012A
}

pub fn a_move_out_decodes_material_amount_and_item_location_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("the satchel window's own request", 11, 250, 300, 0xFFFF_FFFF),
      #("a drop on a bag slot", 252, 7, 1, 5),
      #("a drop on an empty or other slot", 16_383, 65_535, 0, 0),
      #("the largest of every field", 16_383, 0xFFFF_FFFF, 511, 0xFFFF_FFFF),
    ],
    fn(row) {
      let #(name, material_id, count, location, bag_index) = row
      let body = move_out_body(material_id:, count:, location:, bag_index:)
      assert bit_array.byte_size(body) == 11
        as { name <> ": 14 + 32 + 9 + 32 bits fill 11 bytes on the wire" }
      let value =
        SupplySatchelMoveOut(
          material_id:,
          count:,
          place: ItemPlace(location:, bag_index:),
        )
      message_support.assert_codec(
        name:,
        body:,
        value:,
        encode: supply_satchel_move_out.encode,
        decode: supply_satchel_move_out.decode,
      )
      assert result.map(
          client_message.decode(message_id: 0x0184, body:),
          client_message.name,
        )
        == Ok("supply_satchel_move_out")
        as { name <> ": the number 0x0184 names the move out" }
    },
  )
  assert supply_satchel_move_out.message_id == 0x0184
  assert supply_satchel_move_out.encode(SupplySatchelMoveOut(
      material_id: 16_384,
      count: 1,
      place: ItemPlace(location: 300, bag_index: 0),
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "material_id",
      bits: 14,
      value: 16_384,
    ))
    as "a material id of 15 bits does not fit the client's 14"
}

pub fn a_short_move_in_or_move_out_frame_ends_the_connection_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(0x012A, move_in_body(item_guid: 1, count: 1)),
      #(
        0x0184,
        move_out_body(material_id: 11, count: 1, location: 300, bag_index: 0),
      ),
    ],
    fn(row) {
      let #(message_id, body) = row
      int.range(
        from: 0,
        to: bit_array.byte_size(body),
        with: Nil,
        run: fn(_, shorter) {
          let assert Ok(prefix) = bit_array.slice(body, 0, shorter)
          assert client_message.decode(message_id:, body: prefix)
            == Error(client_message.Malformed(
              message_id:,
              error: bit_stream.EndOfData,
            ))
            as "a body that ends inside a field is the client's reader refusing it"
        },
      )
      assert client_message.decode(
          message_id:,
          body: bit_array.append(body, <<0>>),
        )
        != Error(client_message.UnknownMessage(message_id:))
        as "the number is a message the server knows"
    },
  )
}
