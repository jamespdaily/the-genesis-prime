//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01A5 (reputation_changed), server to client: one faction's
//// standing changes: the Faction2 id and the change as a 32-bit float, which
//// the client adds to the standing it holds (a change of 0 does nothing). Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x1a5` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x01A5

/// The body of message 0x01A5, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ReputationChanged {
  ReputationChanged(faction_id: Int, delta: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ReputationChanged) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("faction_id", message.faction_id, 14)
  |> bit_stream.write_float32_bits("delta", message.delta)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ReputationChanged, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(faction_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(delta, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ReputationChanged(faction_id:, delta:))
}
