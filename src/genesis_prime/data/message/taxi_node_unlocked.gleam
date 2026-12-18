//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0186 (taxi_node_unlocked), server to client: one taxi node the
//// player unlocks: the TaxiNode id, 14 bits; the client adds it to its
//// unlocked set when the node is in its taxi graph and its faction fits the
//// player, drops node 0, a type 2 node and a node of the other faction, then
//// raises FlightPathUpdate. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x186` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0186

/// The body of message 0x0186, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type TaxiNodeUnlocked {
  TaxiNodeUnlocked(taxi_node_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: TaxiNodeUnlocked) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("taxi_node_id", message.taxi_node_id, 14)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TaxiNodeUnlocked, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(taxi_node_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(TaxiNodeUnlocked(taxi_node_id:))
}
