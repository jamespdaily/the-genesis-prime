//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06B3 (path_change_result), server to client: the result of a path
//// change request, one CodeEnumGenericError value: a nonzero result clears the
//// change the client holds as pending and the client raises PathChangeResult
//// with it; the handler does not check for a missing path, so the server sends
//// message 0x06BC before it. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x6b3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x06B3

/// The body of message 0x06B3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PathChangeResult {
  PathChangeResult(result: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PathChangeResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("result", message.result, 8)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PathChangeResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PathChangeResult(result:))
}
