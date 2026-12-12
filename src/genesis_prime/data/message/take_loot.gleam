//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x014F (take_loot), client to server: the player takes a loot: the
//// loot's owner unit id, the loot id (the pickup unit's id) and one bit that
//// the loot window sets to ask for one item; the Loot command sends the owner
//// the loot manager holds for the pickup unit and the pickup unit's id, with
//// the bit 0 (opcode.0x14f). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x14f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x014F

/// The body of message 0x014F, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TakeLoot {
  TakeLoot(owner_unit_id: Int, loot_id: Int, one_item: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TakeLoot) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("owner_unit_id", message.owner_unit_id, 32)
  |> bit_stream.write_unsigned("loot_id", message.loot_id, 32)
  |> bit_stream.write_unsigned("one_item", message.one_item, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TakeLoot, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(owner_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(loot_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(one_item, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TakeLoot(owner_unit_id:, loot_id:, one_item:))
}
