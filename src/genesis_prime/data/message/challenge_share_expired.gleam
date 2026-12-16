//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00AA (challenge_share_expired), server to client: a shared
//// challenge's answer time ran out; HandleWorldMessage calls no function for
//// it. Its fields are listed in `schema.toml` with the client's evidence, and
//// the fact file's `opcode.0xaa` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00AA

/// The body of message 0x00AA, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChallengeShareExpired {
  ChallengeShareExpired(challenge_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: ChallengeShareExpired) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(ChallengeShareExpired, DecodeError) {
  Error(bit_stream.EndOfData)
}
