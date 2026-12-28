//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one heal of a transference entry: the unit
//// healed, the amount, the vital (the Vital id), the part the vital had no
//// room for and the part a heal absorb took. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `0x14009f610`
//// names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type TransferenceHeal {
  TransferenceHeal(
    unit_healed: Int,
    heal_amount: Int,
    vital_type: Int,
    overheal: Int,
    absorption: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: TransferenceHeal) -> Writer {
  writer
  |> bit_stream.write_unsigned("unit_healed", record.unit_healed, 32)
  |> bit_stream.write_unsigned("heal_amount", record.heal_amount, 32)
  |> bit_stream.write_unsigned("vital_type", record.vital_type, 5)
  |> bit_stream.write_unsigned("overheal", record.overheal, 32)
  |> bit_stream.write_unsigned("absorption", record.absorption, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(TransferenceHeal, Reader), DecodeError) {
  use #(unit_healed, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(heal_amount, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(vital_type, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  use #(overheal, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(absorption, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    TransferenceHeal(
      unit_healed:,
      heal_amount:,
      vital_type:,
      overheal:,
      absorption:,
    ),
    reader,
  ))
}
