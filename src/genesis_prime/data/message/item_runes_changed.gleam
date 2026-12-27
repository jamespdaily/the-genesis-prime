//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x056D (item_runes_changed), server to client: a held item's runes:
//// the item's guid, its rune slot word and the Item2 id of the rune in each
//// slot; the client rebuilds the item's properties and raises ItemModified, so
//// an open rune window redraws. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x56d` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x056D

/// The body of message 0x056D, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ItemRunesChanged {
  ItemRunesChanged(item_guid: Int, rune_slots: Int, rune_item_ids: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ItemRunesChanged) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("item_guid", message.item_guid, 64)
  |> bit_stream.write_unsigned("rune_slots", message.rune_slots, 32)
  |> bit_stream.write_unsigned_array(
    "rune_item_ids",
    message.rune_item_ids,
    5,
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ItemRunesChanged, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item_guid, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(rune_slots, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(rune_item_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    5,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ItemRunesChanged(item_guid:, rune_slots:, rune_item_ids:))
}
