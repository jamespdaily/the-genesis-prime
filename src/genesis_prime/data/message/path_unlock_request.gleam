//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06BD (path_unlock_request), client to server: the client's
//// request to unlock a path: the path; the client sends it only when the path
//// is not yet unlocked and the player holds the unlock cost, and the result
//// comes back in message 0x06BE. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x6bd` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x06BD

/// The body of message 0x06BD, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PathUnlockRequest {
  PathUnlockRequest(path: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PathUnlockRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("path", message.path, 3)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PathUnlockRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(path, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PathUnlockRequest(path:))
}
