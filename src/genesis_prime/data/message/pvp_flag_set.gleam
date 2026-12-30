//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0173 (pvp_flag_set), client to server: the client turns its PvP
//// flag on (1) or off (0); while the time until the flag goes off runs it
//// sends 1, which keeps the flag. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x173` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0173

/// The body of message 0x0173, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PvpFlagSet {
  PvpFlagSet(on: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PvpFlagSet) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("on", message.on, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PvpFlagSet, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(on, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PvpFlagSet(on:))
}
