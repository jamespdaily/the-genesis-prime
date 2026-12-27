//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x068E (pet_stance_chosen), client to server: the player picks a
//// pet stance: the pet's unit id, 0 for all the player's pets, then the stance
//// as one bit, 0x01 Assist, 0x02 Stay, 0x04 Passive, 0x08 Defensive or 0x10
//// Aggressive; the client changes its stance text before any answer. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x68e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x068E

/// The body of message 0x068E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PetStanceChosen {
  PetStanceChosen(unit_id: Int, stance: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PetStanceChosen) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned("stance", message.stance, 5)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PetStanceChosen, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(stance, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PetStanceChosen(unit_id:, stance:))
}
