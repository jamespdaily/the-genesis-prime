//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x082F (vanity_pet_request), client to server: the client's request
//// to summon the vanity pet of a Spell4Base, or to dismiss it when it is out;
//// both buttons of the collection window send it. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x82f` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x082F

/// The body of message 0x082F, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type VanityPetRequest {
  VanityPetRequest(spell4_base_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: VanityPetRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("spell4_base_id", message.spell4_base_id, 18)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(VanityPetRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(spell4_base_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    18,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(VanityPetRequest(spell4_base_id:))
}
