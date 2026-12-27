//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x052D (random_homes_request), client to server: asks for the list
//// of random homes, with an empty body; the client sends it at most once a
//// second (opcode.0x52d). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x52d` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x052D

/// The body of message 0x052D, which is empty.
pub type RandomHomesRequest {
  RandomHomesRequest
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: RandomHomesRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RandomHomesRequest, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(RandomHomesRequest)
}
