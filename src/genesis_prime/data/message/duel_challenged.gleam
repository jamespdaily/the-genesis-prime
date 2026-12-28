//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0896 (duel_challenged), server to client: a player challenged
//// another to a duel: the two are asked and wait, and any other client prints
//// a line with both names. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x896` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0896

/// The body of message 0x0896, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type DuelChallenged {
  DuelChallenged(challenger_unit_id: Int, opponent_unit_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: DuelChallenged) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "challenger_unit_id",
    message.challenger_unit_id,
    32,
  )
  |> bit_stream.write_unsigned("opponent_unit_id", message.opponent_unit_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(DuelChallenged, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(challenger_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(opponent_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(DuelChallenged(challenger_unit_id:, opponent_unit_id:))
}
