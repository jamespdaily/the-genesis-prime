//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x010E (housing_basics), server to client: the housing basics: a
//// residence id, a second 64-bit id and the privacy; the handler stores the
//// three at game 0x7508, 0x7510 and 0x7518, a residence id other than 0 makes
//// the player a residence owner (HousingLib.IsResidenceOwner), which gates the
//// Recall frame's House entry, a change in privacy bit 0 raises
//// HousingPrivacyUpdated, and every message raises HousingBasicsUpdated
//// (opcode.0x10e). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x10e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x010E

/// The body of message 0x010E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingBasics {
  HousingBasics(
    residence_id: Int,
    /// Open: What does the client use the second 64-bit value for? The handler
    /// stores it and no reader of it was traced; bezgelor calls it the
    /// community residence (opcode.0x10e).
    field_2: Int,
    privacy: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingBasics) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("residence_id", message.residence_id, 64)
  |> bit_stream.write_unsigned("field_2", message.field_2, 64)
  |> bit_stream.write_unsigned("privacy", message.privacy, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingBasics, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(residence_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(field_2, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(privacy, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingBasics(residence_id:, field_2:, privacy:))
}
