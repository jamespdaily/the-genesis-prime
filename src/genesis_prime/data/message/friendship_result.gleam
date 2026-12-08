//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03C4 (friendship_result), server to client: the answer to a
//// friendship request: the name the request was about and the result (6 bits,
//// FriendshipLib.FriendshipResult 0 to 40, 27 has no name); the client raises
//// FriendshipResult, and FriendsList prints the result's text to the System
//// channel and ignores the name; a result of 30 (ThrottledRequest) first makes
//// the client re-send its presence or arm a timer (the timer's unit is not
//// read). Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x3c4` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03C4

/// The body of message 0x03C4, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FriendshipResult {
  FriendshipResult(name: String, result: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FriendshipResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_unsigned("result", message.result, 6)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FriendshipResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 6))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FriendshipResult(name:, result:))
}
