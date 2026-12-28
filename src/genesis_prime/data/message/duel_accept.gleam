//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00E8 (duel_accept), client to server: the client's yes to the
//// challenge made to its player; its body is empty. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `opcode.0xe8`
//// names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00E8

/// The body of message 0x00E8, which is empty.
pub type DuelAccept {
  DuelAccept
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: DuelAccept) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(DuelAccept, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(DuelAccept)
}
