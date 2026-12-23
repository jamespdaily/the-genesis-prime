//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one pair of an objective update: a
//// WorldSocket id and the WorldLocation2 row it is shown at. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `0x14007b490` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type PublicEventSocket {
  PublicEventSocket(world_socket_id: Int, world_location_id: Int)
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: PublicEventSocket,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("world_socket_id", record.world_socket_id, 14)
  |> bit_stream.write_unsigned(
    "world_location_id",
    record.world_location_id,
    17,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(PublicEventSocket, Reader), DecodeError) {
  use #(world_socket_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(world_location_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    17,
  ))
  Ok(#(PublicEventSocket(world_socket_id:, world_location_id:), reader))
}
