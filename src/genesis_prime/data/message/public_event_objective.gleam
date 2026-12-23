//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0132 (public_event_objective), server to client: one objective of
//// a public event the client takes part in, as it now stands. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x132` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/public_event_objective_update.{
  type PublicEventObjectiveUpdate,
}
import gleam/result

/// The message's number.
pub const message_id = 0x0132

/// The body of message 0x0132, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PublicEventObjective {
  PublicEventObjective(objective: PublicEventObjectiveUpdate)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PublicEventObjective) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> public_event_objective_update.write(message.objective)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PublicEventObjective, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(objective, reader) <- result.try(public_event_objective_update.read(
    reader,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PublicEventObjective(objective:))
}
