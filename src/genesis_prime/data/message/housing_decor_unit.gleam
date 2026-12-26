//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x053A (housing_decor_unit), server to client: the unit that stands
//// for a decor's active prop: the residence, the decor id and the unit id
//// (opcode.0x53a). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x53a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x053A

/// The body of message 0x053A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingDecorUnit {
  HousingDecorUnit(
    residence_realm: Int,
    residence_id: Int,
    decor_id: Int,
    unit_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingDecorUnit) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("residence_realm", message.residence_realm, 14)
  |> bit_stream.write_unsigned("residence_id", message.residence_id, 64)
  |> bit_stream.write_unsigned("decor_id", message.decor_id, 64)
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingDecorUnit, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(residence_realm, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(residence_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(decor_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingDecorUnit(residence_realm:, residence_id:, decor_id:, unit_id:))
}
