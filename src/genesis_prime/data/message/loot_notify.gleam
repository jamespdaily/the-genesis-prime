//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x07F2 (loot_notify), server to client: the loot list of one unit:
//// the owner unit id, the parent unit id, an explosion bit and a 32-bit count,
//// then one item for each; the client keeps each item in its loot manager
//// under the loot id and shows it by its loot type; a parent id that is not 0
//// is kept at the owner's 0x36a8, and its use in the owner's loot spray (the
//// scale of the parent unit) is a lead the saved C shows only by the test of
//// 0; with the explosion bit set the client files each item again under an id
//// it makes itself, so a later message that names an item by the server's loot
//// id cannot find it (opcode.0x7f2). Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `0x1400a4b20` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/loot_item.{type LootItem}
import gleam/result

/// The message's number.
pub const message_id = 0x07F2

/// The body of message 0x07F2, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type LootNotify {
  LootNotify(
    owner_unit_id: Int,
    /// Open: Does the owner's loot spray need a parent unit id (the scale of
    /// the parent unit)? The client keeps a parent id that is not 0 at the
    /// owner's 0x36a8 and the saved C shows its use only by the test of 0
    /// (0x1400a4b20); the server sends 0.
    parent_unit_id: Int,
    explosion: Int,
    items: List(LootItem),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: LootNotify) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("owner_unit_id", message.owner_unit_id, 32)
  |> bit_stream.write_unsigned("parent_unit_id", message.parent_unit_id, 32)
  |> bit_stream.write_unsigned("explosion", message.explosion, 1)
  |> bit_stream.write_array("items", message.items, 32, loot_item.write)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(LootNotify, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(owner_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(parent_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(explosion, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(items, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    loot_item.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(LootNotify(owner_unit_id:, parent_unit_id:, explosion:, items:))
}
