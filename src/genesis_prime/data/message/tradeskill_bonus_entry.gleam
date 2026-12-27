//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one bonus of the 0x084C list: the bonus
//// kind (TradeskillBonus.tradeskillBonusEnum), its three filters (the
//// tradeskill, an output item type or an element, a material item type; 0
//// matches any) and its value as a float and as a whole number. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x84c` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type TradeskillBonusEntry {
  TradeskillBonusEntry(
    bonus_kind: Int,
    object_id_primary: Int,
    object_id_secondary: Int,
    object_id_tertiary: Int,
    value: Int,
    value_int: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: TradeskillBonusEntry,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("bonus_kind", record.bonus_kind, 32)
  |> bit_stream.write_unsigned(
    "object_id_primary",
    record.object_id_primary,
    32,
  )
  |> bit_stream.write_unsigned(
    "object_id_secondary",
    record.object_id_secondary,
    32,
  )
  |> bit_stream.write_unsigned(
    "object_id_tertiary",
    record.object_id_tertiary,
    32,
  )
  |> bit_stream.write_float32_bits("value", record.value)
  |> bit_stream.write_unsigned("value_int", record.value_int, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(TradeskillBonusEntry, Reader), DecodeError) {
  use #(bonus_kind, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(object_id_primary, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(object_id_secondary, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(object_id_tertiary, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(value, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(value_int, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    TradeskillBonusEntry(
      bonus_kind:,
      object_id_primary:,
      object_id_secondary:,
      object_id_tertiary:,
      value:,
      value_int:,
    ),
    reader,
  ))
}
