//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0894 (duel_ended), server to client: a duel or a challenge ended;
//// with reason 5 every client that receives it clears its duel, and any reason
//// but 0, 4 and 5 is a forfeit to the client, so which end 1, 2 and 3 stand
//// for is a guess. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x894` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/duel_end_reason.{type DuelEndReason}
import gleam/result

/// The message's number.
pub const message_id = 0x0894

/// The body of message 0x0894, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type DuelEnded {
  DuelEnded(winner_unit_id: Int, loser_unit_id: Int, reason: DuelEndReason)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: DuelEnded) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("winner_unit_id", message.winner_unit_id, 32)
  |> bit_stream.write_unsigned("loser_unit_id", message.loser_unit_id, 32)
  |> bit_stream.write_unsigned(
    "reason",
    duel_end_reason.to_value(message.reason),
    3,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(DuelEnded, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(winner_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(loser_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(reason, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  let reason = duel_end_reason.from_value(reason)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(DuelEnded(winner_unit_id:, loser_unit_id:, reason:))
}
