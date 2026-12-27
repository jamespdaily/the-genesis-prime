//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05BC (finder_ready_check_off), server to client: the ready match
//// is off and the player is back in the queue; an empty body. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x5bc` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x05BC

/// The body of message 0x05BC, which is empty.
pub type FinderReadyCheckOff {
  FinderReadyCheckOff
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: FinderReadyCheckOff) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderReadyCheckOff, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(FinderReadyCheckOff)
}
