//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x053C (housing_edit_mode), client to server: the player turned
//// house edit mode on or off: the residence, then one bit for on; the client
//// waits for no answer (opcode.0x53c). Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x53c` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x053C

/// The body of message 0x053C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingEditMode {
  HousingEditMode(residence_realm: Int, residence_id: Int, enabled: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingEditMode) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("residence_realm", message.residence_realm, 14)
  |> bit_stream.write_unsigned("residence_id", message.residence_id, 64)
  |> bit_stream.write_unsigned("enabled", message.enabled, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingEditMode, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(residence_realm, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(residence_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(enabled, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingEditMode(residence_realm:, residence_id:, enabled:))
}
