//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x071A (saved_instances), server to client: the player's saved
//// instances, one line of chat for each and a none line for a count of 0. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x71a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/saved_instance.{type SavedInstance}
import gleam/result

/// The message's number.
pub const message_id = 0x071A

/// The body of message 0x071A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type SavedInstances {
  SavedInstances(instances: List(SavedInstance))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: SavedInstances) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "instances",
    message.instances,
    32,
    saved_instance.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(SavedInstances, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(instances, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    saved_instance.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(SavedInstances(instances:))
}
