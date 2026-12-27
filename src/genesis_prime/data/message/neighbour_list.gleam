//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0507 (neighbour_list), server to client: the whole neighbour
//// list, which replaces the one the client holds; a count of 0 leaves an empty
//// list. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x507` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/neighbour_entry.{type NeighbourEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x0507

/// The body of message 0x0507, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type NeighbourList {
  NeighbourList(neighbours: List(NeighbourEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: NeighbourList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "neighbours",
    message.neighbours,
    32,
    neighbour_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(NeighbourList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(neighbours, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    neighbour_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(NeighbourList(neighbours:))
}
