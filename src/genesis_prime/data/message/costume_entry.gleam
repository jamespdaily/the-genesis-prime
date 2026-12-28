//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one costume as the server sends it: its
//// index, the mask of the shown slots, its kind, the Item2 id of each of the
//// seven pieces (0 for none) and the dyes of each. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `opcode.0xd8`
//// names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type CostumeEntry {
  CostumeEntry(
    index: Int,
    shown_slots: Int,
    kind: Int,
    item_chest: Int,
    item_legs: Int,
    item_head: Int,
    item_shoulder: Int,
    item_feet: Int,
    item_hands: Int,
    item_weapon: Int,
    dye_chest: Int,
    dye_legs: Int,
    dye_head: Int,
    dye_shoulder: Int,
    dye_feet: Int,
    dye_hands: Int,
    dye_weapon: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: CostumeEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("index", record.index, 32)
  |> bit_stream.write_unsigned("shown_slots", record.shown_slots, 32)
  |> bit_stream.write_unsigned("kind", record.kind, 2)
  |> bit_stream.write_unsigned("item_chest", record.item_chest, 32)
  |> bit_stream.write_unsigned("item_legs", record.item_legs, 32)
  |> bit_stream.write_unsigned("item_head", record.item_head, 32)
  |> bit_stream.write_unsigned("item_shoulder", record.item_shoulder, 32)
  |> bit_stream.write_unsigned("item_feet", record.item_feet, 32)
  |> bit_stream.write_unsigned("item_hands", record.item_hands, 32)
  |> bit_stream.write_unsigned("item_weapon", record.item_weapon, 32)
  |> bit_stream.write_unsigned("dye_chest", record.dye_chest, 32)
  |> bit_stream.write_unsigned("dye_legs", record.dye_legs, 32)
  |> bit_stream.write_unsigned("dye_head", record.dye_head, 32)
  |> bit_stream.write_unsigned("dye_shoulder", record.dye_shoulder, 32)
  |> bit_stream.write_unsigned("dye_feet", record.dye_feet, 32)
  |> bit_stream.write_unsigned("dye_hands", record.dye_hands, 32)
  |> bit_stream.write_unsigned("dye_weapon", record.dye_weapon, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(CostumeEntry, Reader), DecodeError) {
  use #(index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(shown_slots, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(kind, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use #(item_chest, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(item_legs, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(item_head, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(item_shoulder, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(item_feet, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(item_hands, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(item_weapon, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(dye_chest, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(dye_legs, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(dye_head, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(dye_shoulder, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(dye_feet, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(dye_hands, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(dye_weapon, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  Ok(#(
    CostumeEntry(
      index:,
      shown_slots:,
      kind:,
      item_chest:,
      item_legs:,
      item_head:,
      item_shoulder:,
      item_feet:,
      item_hands:,
      item_weapon:,
      dye_chest:,
      dye_legs:,
      dye_head:,
      dye_shoulder:,
      dye_feet:,
      dye_hands:,
      dye_weapon:,
    ),
    reader,
  ))
}
