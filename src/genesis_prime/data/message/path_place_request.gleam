//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00F3 (path_place_request), client to server: the player claims a
//// place of a path mission: the PathMission id and the node's number inside
//// its area; the client changes no progress of its own. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0xf3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00F3

/// The body of message 0x00F3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PathPlaceRequest {
  PathPlaceRequest(path_mission_id: Int, node: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PathPlaceRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("path_mission_id", message.path_mission_id, 15)
  |> bit_stream.write_unsigned("node", message.node, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PathPlaceRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(path_mission_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    15,
  ))
  use #(node, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PathPlaceRequest(path_mission_id:, node:))
}
