//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0914 (ability_charges), server to client: the charges the player
//// holds of one ability: the Spell4Base id and the number held, which the
//// client caps at the ability's most and keeps; it never spends or gives back
//// a charge itself, so the server writes this after each spend and each
//// recharge step, and a message for a base with no spell in the ability book
//// or no charge data is dropped. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x914` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0914

/// The body of message 0x0914, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AbilityCharges {
  AbilityCharges(spell4_base_id: Int, charges: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AbilityCharges) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("spell4_base_id", message.spell4_base_id, 18)
  |> bit_stream.write_unsigned("charges", message.charges, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AbilityCharges, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(spell4_base_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    18,
  ))
  use #(charges, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AbilityCharges(spell4_base_id:, charges:))
}
