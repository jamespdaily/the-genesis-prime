//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0068 (pet_added), server to client: a pet of the player: the
//// pet's unit id, the Spell4 id of the summon spell that made it, the stances
//// it may take and the one it has. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x68` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0068

/// The body of message 0x0068, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PetAdded {
  PetAdded(unit_id: Int, spell4_id: Int, valid_stances: Int, stance: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PetAdded) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned("spell4_id", message.spell4_id, 17)
  |> bit_stream.write_unsigned("valid_stances", message.valid_stances, 5)
  |> bit_stream.write_unsigned("stance", message.stance, 5)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PetAdded, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(spell4_id, reader) <- result.try(bit_stream.read_unsigned(reader, 17))
  use #(valid_stances, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use #(stance, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PetAdded(unit_id:, spell4_id:, valid_stances:, stance:))
}
