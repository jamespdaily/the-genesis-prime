//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x018C (trade_accept), client to server: the client accepts the
//// trade invite it holds, with an empty body. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x18c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x018C

/// The body of message 0x018C, which is empty.
pub type TradeAccept {
  TradeAccept
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: TradeAccept) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(TradeAccept, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(TradeAccept)
}
