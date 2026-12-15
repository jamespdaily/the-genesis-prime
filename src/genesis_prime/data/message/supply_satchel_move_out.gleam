//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0184 (supply_satchel_move_out), client to server: the client
//// moves crafting material out of the supply satchel into the bags: the
//// material id, the count and the place it goes to; the place is location 300
//// and index 0xffffffff when no slot is named, the slot of a target holding
//// the same Item2 when dropped on one, and else location 0 and index 0; the
//// client sets no wait for it. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x184` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/item_place.{type ItemPlace}
import gleam/result

/// The message's number.
pub const message_id = 0x0184

/// The body of message 0x0184, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type SupplySatchelMoveOut {
  SupplySatchelMoveOut(material_id: Int, count: Int, place: ItemPlace)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: SupplySatchelMoveOut) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("material_id", message.material_id, 14)
  |> bit_stream.write_unsigned("count", message.count, 32)
  |> item_place.write(message.place)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(SupplySatchelMoveOut, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(material_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(place, reader) <- result.try(item_place.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(SupplySatchelMoveOut(material_id:, count:, place:))
}
