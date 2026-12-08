//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06B4 (path_clear), server to client: tells the client to drop
//// every path episode it holds and its missions, so the episode the server
//// sends next is the first copy; the client ignores it until it has a path, so
//// it follows message 0x06BC. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x6b4` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x06B4

/// The body of message 0x06B4, which is empty.
pub type PathClear {
  PathClear
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: PathClear) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PathClear, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(PathClear)
}
