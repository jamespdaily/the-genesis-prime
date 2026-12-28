//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00EB (duel_failed), server to client: why a challenge to a duel
//// failed; the client prints one text for each reason and changes no duel
//// state. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0xeb` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/duel_failure.{type DuelFailure}
import gleam/result

/// The message's number.
pub const message_id = 0x00EB

/// The body of message 0x00EB, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type DuelFailed {
  DuelFailed(reason: DuelFailure)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: DuelFailed) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "reason",
    duel_failure.to_value(message.reason),
    5,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(DuelFailed, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(reason, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  let reason = duel_failure.from_value(reason)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(DuelFailed(reason:))
}
