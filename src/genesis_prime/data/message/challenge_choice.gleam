//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00C5 (challenge_choice), client to server: the player's choice
//// about a challenge: 1 activate, 2 abandon, 14 accept a shared challenge, 15
//// reject one; the client's senders always write the 32-bit value 0, so a
//// message with another value is not the client's. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `opcode.0xc5`
//// names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00C5

/// The body of message 0x00C5, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChallengeChoice {
  ChallengeChoice(challenge_id: Int, choice: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: ChallengeChoice) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(ChallengeChoice, DecodeError) {
  Error(bit_stream.EndOfData)
}
