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
pub fn encode(message: ChallengeChoice) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("challenge_id", message.challenge_id, 14)
  |> bit_stream.write_unsigned("choice", message.choice, 5)
  |> bit_stream.write_constant("value", 0, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChallengeChoice, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(challenge_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(choice, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use reader <- result.try(bit_stream.read_constant(reader, "value", 32, 0))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChallengeChoice(challenge_id:, choice:))
}
