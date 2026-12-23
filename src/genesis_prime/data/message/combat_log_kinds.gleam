//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0249 (combat_log_kinds), client to server: the client's combat
//// log kind word (game 0x7ba8) after the player changed one of the 13 other
//// combat log options; each of its 14 bits hides the entries of the kinds the
//// filter 0x1403c2ee0 maps to it, and the writer 0x14007d010 has no reader.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0xd5.combat_log_options` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0249

/// The body of message 0x0249, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CombatLogKinds {
  CombatLogKinds(hidden_kinds: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CombatLogKinds) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_below(
    "hidden_kinds",
    message.hidden_kinds,
    32,
    16_384,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CombatLogKinds, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(hidden_kinds, reader) <- result.try(bit_stream.read_unsigned_below(
    reader,
    "hidden_kinds",
    32,
    16_384,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CombatLogKinds(hidden_kinds:))
}
