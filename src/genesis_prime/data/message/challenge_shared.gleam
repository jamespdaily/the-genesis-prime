//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00A9 (challenge_shared), server to client: another player shares
//// a challenge: the client raises ChallengeShared and waits for the player's
//// answer (0x00C5 choice 14 or 15). Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0xa9` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00A9

/// The body of message 0x00A9, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChallengeShared {
  ChallengeShared(
    challenge_id: Int,
    /// Open: What does the 32-bit value hold? No function of the saved C reads
    /// it; bezgelor sends the sharer's unit id.
    sharer_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ChallengeShared) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("challenge_id", message.challenge_id, 14)
  |> bit_stream.write_unsigned("sharer_id", message.sharer_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChallengeShared, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(challenge_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(sharer_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChallengeShared(challenge_id:, sharer_id:))
}
