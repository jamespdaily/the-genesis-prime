//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x013E (pvp_flag_timer), server to client: the time until the
//// player's PvP flag goes off, which the client counts down; it does not clear
//// the flag itself. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x13e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x013E

/// The body of message 0x013E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PvpFlagTimer {
  PvpFlagTimer(time_left_ms: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PvpFlagTimer) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("time_left_ms", message.time_left_ms, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PvpFlagTimer, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(time_left_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PvpFlagTimer(time_left_ms:))
}
