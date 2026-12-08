//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x04DF (housing_residences), server to client: the player's
//// residences: a 32-bit count, then one record each; the client applies each
//// record in order (ApplyResidenceRecord): a record whose HousingPropertyInfo
//// row is missing is ignored, a record is the player's own residence when its
//// owner character id and realm are the player's, a remove flag of 0 updates
//// the entry or creates it and a 1 drops it, and after the last record the
//// client raises HousingPropertiesRecieved (opcode.0x4df). Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x4df` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/housing_residence.{type HousingResidence}
import gleam/result

/// The message's number.
pub const message_id = 0x04DF

/// The body of message 0x04DF, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingResidences {
  HousingResidences(residences: List(HousingResidence))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingResidences) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "residences",
    message.residences,
    32,
    housing_residence.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingResidences, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(residences, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    housing_residence.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingResidences(residences:))
}
