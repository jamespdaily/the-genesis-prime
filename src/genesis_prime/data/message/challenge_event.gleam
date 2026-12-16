//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00C6 (challenge_event), server to client: a challenge event: for
//// a challenge in the Challenge table that holds a record from 0x00C7 the kind
//// chooses it (0 unlocked, 1 activated, 3 abandoned, 4 ended by time, 5 ended
//// by leaving the area, 8 completed, 9 tier achieved and so on); kinds 8 and 9
//// carry the 0-based tier index, which the client shows plus 1; without a
//// record the client ignores the message, and for an id with no Challenge row
//// only kind 13 is accepted. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0xc6` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00C6

/// The body of message 0x00C6, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChallengeEvent {
  ChallengeEvent(challenge_id: Int, kind: Int, value: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: ChallengeEvent) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(ChallengeEvent, DecodeError) {
  Error(bit_stream.EndOfData)
}
