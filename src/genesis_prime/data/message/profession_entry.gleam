//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one tradeskill's record as 0x0856 and
//// 0x0860 carry it (the client reads both with 0x1400a3850): the tradeskill
//// id, the experience, the active word (bit 0 is the flag), the property
//// proficiency mask, the talent points and 40 bytes that hold the
//// TradeskillBonus id picked in each of ten talent tiers, by tier index, 0 for
//// none; each record replaces all of them. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x856` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type ProfessionEntry {
  ProfessionEntry(
    tradeskill_id: Int,
    experience: Int,
    active: Int,
    property_proficiency_mask: Int,
    talent_points: Int,
    talent_bonus_ids: BitArray,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: ProfessionEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("tradeskill_id", record.tradeskill_id, 32)
  |> bit_stream.write_unsigned("experience", record.experience, 32)
  |> bit_stream.write_unsigned("active", record.active, 32)
  |> bit_stream.write_unsigned(
    "property_proficiency_mask",
    record.property_proficiency_mask,
    32,
  )
  |> bit_stream.write_unsigned("talent_points", record.talent_points, 32)
  |> bit_stream.write_raw_bytes("talent_bonus_ids", record.talent_bonus_ids, 40)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(ProfessionEntry, Reader), DecodeError) {
  use #(tradeskill_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(experience, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(active, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(property_proficiency_mask, reader) <- result.try(
    bit_stream.read_unsigned(reader, 32),
  )
  use #(talent_points, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(talent_bonus_ids, reader) <- result.try(bit_stream.read_raw_bytes(
    reader,
    40,
  ))
  Ok(#(
    ProfessionEntry(
      tradeskill_id:,
      experience:,
      active:,
      property_proficiency_mask:,
      talent_points:,
      talent_bonus_ids:,
    ),
    reader,
  ))
}
