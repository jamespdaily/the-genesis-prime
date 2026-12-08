//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06BE (path_unlock_result), server to client: the result of a path
//// unlock request and the new unlocked paths, bit n for path n: with a result
//// of 0 the client replaces its unlocked paths, and it raises PathUnlockResult
//// with the result; the handler does not check for a missing path, so the
//// server sends message 0x06BC before it. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x6be` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x06BE

/// The body of message 0x06BE, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PathUnlockResult {
  PathUnlockResult(result: Int, unlocked_paths: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PathUnlockResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("result", message.result, 8)
  |> bit_stream.write_unsigned("unlocked_paths", message.unlocked_paths, 4)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PathUnlockResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(unlocked_paths, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    4,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PathUnlockResult(result:, unlocked_paths:))
}
