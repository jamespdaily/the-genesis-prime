//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one tile of the store: a group of offers,
//// with the categories that list it and its place in each. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `0x1400a0fa0` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/store_offer.{type StoreOffer}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type StoreOfferGroup {
  StoreOfferGroup(
    group_id: Int,
    display_flags: Int,
    name: String,
    description: String,
    display_info_id: Int,
    offers: List(StoreOffer),
    category_ids: List(Int),
    category_positions: List(Int),
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: StoreOfferGroup) -> Writer {
  writer
  |> bit_stream.write_unsigned("group_id", record.group_id, 32)
  |> bit_stream.write_unsigned("display_flags", record.display_flags, 32)
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_wide_text("description", record.description)
  |> bit_stream.write_unsigned("display_info_id", record.display_info_id, 14)
  |> bit_stream.write_array("offers", record.offers, 32, store_offer.write)
  |> bit_stream.write_unsigned_array(
    "category_ids",
    record.category_ids,
    32,
    32,
  )
  |> bit_stream.write_unsigned_array_like(
    "category_positions",
    record.category_positions,
    record.category_ids,
    32,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(StoreOfferGroup, Reader), DecodeError) {
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(display_flags, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(description, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(display_info_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(offers, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    store_offer.read,
  ))
  use #(category_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    32,
    32,
  ))
  use #(category_positions, reader) <- result.try(
    bit_stream.read_unsigned_array_like(reader, category_ids, 32),
  )
  Ok(#(
    StoreOfferGroup(
      group_id:,
      display_flags:,
      name:,
      description:,
      display_info_id:,
      offers:,
      category_ids:,
      category_positions:,
    ),
    reader,
  ))
}
