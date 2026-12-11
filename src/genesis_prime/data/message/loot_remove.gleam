//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x08A1 (loot_remove), server to client: the loot of one unit is
//// gone: the owner unit id; the client removes the owner's entry from its loot
//// manager and takes its loot ids out of the roll and master-loot sets
//// (opcode.0x8a1). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x8a1` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x08A1

/// The body of message 0x08A1, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type LootRemove {
  LootRemove(owner_unit_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: LootRemove) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("owner_unit_id", message.owner_unit_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(LootRemove, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(owner_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(LootRemove(owner_unit_id:))
}
