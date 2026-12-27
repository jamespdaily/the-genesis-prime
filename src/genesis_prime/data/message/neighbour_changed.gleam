//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0519 (neighbour_changed), server to client: one change of the
//// neighbour list: the entry, then whether it is added, its level set,
//// removed, or to be asked about again. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x519` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/neighbour_change.{type NeighbourChange}
import genesis_prime/data/message/neighbour_entry.{type NeighbourEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x0519

/// The body of message 0x0519, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type NeighbourChanged {
  NeighbourChanged(entry: NeighbourEntry, change: NeighbourChange)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: NeighbourChanged) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> neighbour_entry.write(message.entry)
  |> bit_stream.write_unsigned(
    "change",
    neighbour_change.to_value(message.change),
    3,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(NeighbourChanged, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entry, reader) <- result.try(neighbour_entry.read(reader))
  use #(change, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  let change = neighbour_change.from_value(change)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(NeighbourChanged(entry:, change:))
}
