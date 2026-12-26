//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04EC (housing_decor_crate_all), client to server: put all placed
//// decor of the residence in the crate (opcode.0x4ec). Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x4ec` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x04EC

/// The body of message 0x04EC, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingDecorCrateAll {
  HousingDecorCrateAll(residence_realm: Int, residence_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingDecorCrateAll) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("residence_realm", message.residence_realm, 14)
  |> bit_stream.write_unsigned("residence_id", message.residence_id, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingDecorCrateAll, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(residence_realm, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(residence_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingDecorCrateAll(residence_realm:, residence_id:))
}
