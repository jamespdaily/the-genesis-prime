//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0893 (duel_countdown), server to client: the duel was accepted
//// and counts down: every client that receives it shows the countdown, so only
//// the two are sent it. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x893` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0893

/// The body of message 0x0893, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type DuelCountdown {
  DuelCountdown(challenger_unit_id: Int, opponent_unit_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: DuelCountdown) -> Result(BitArray, EncodeError) {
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
pub fn decode(body: BitArray) -> Result(DuelCountdown, DecodeError) {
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
  Ok(DuelCountdown(challenger_unit_id:, opponent_unit_id:))
}
