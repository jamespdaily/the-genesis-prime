//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one store offer: its names, list prices,
//// end, prices and the things it holds. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `0x1400a0dc0` names the
//// record.

import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/store_offer_item.{type StoreOfferItem}
import genesis_prime/data/message/store_offer_price.{type StoreOfferPrice}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type StoreOffer {
  StoreOffer(
    offer_id: Int,
    name: String,
    description: String,
    premium_list_price: Int,
    alternative_list_price: Int,
    /// Open: Does a player see anything of these 32 bits of an offer? The
    /// server sends the number the offer list holds.
    field_6: Int,
    end_time: Int,
    required_tier: Int,
    prices: List(StoreOfferPrice),
    items: List(StoreOfferItem),
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: StoreOffer) -> Writer {
  writer
  |> bit_stream.write_unsigned("offer_id", record.offer_id, 32)
  |> bit_stream.write_wide_text("name", record.name)
  |> bit_stream.write_wide_text("description", record.description)
  |> bit_stream.write_float32_bits(
    "premium_list_price",
    record.premium_list_price,
  )
  |> bit_stream.write_float32_bits(
    "alternative_list_price",
    record.alternative_list_price,
  )
  |> bit_stream.write_unsigned("field_6", record.field_6, 32)
  |> bit_stream.write_unsigned("end_time", record.end_time, 64)
  |> bit_stream.write_unsigned("required_tier", record.required_tier, 8)
  |> bit_stream.write_array(
    "prices",
    record.prices,
    32,
    store_offer_price.write,
  )
  |> bit_stream.write_array("items", record.items, 32, store_offer_item.write)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(StoreOffer, Reader), DecodeError) {
  use #(offer_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(description, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(premium_list_price, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(alternative_list_price, reader) <- result.try(
    bit_stream.read_float32_bits(reader),
  )
  use #(field_6, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(end_time, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(required_tier, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(prices, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    store_offer_price.read,
  ))
  use #(items, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    store_offer_item.read,
  ))
  Ok(#(
    StoreOffer(
      offer_id:,
      name:,
      description:,
      premium_list_price:,
      alternative_list_price:,
      field_6:,
      end_time:,
      required_tier:,
      prices:,
      items:,
    ),
    reader,
  ))
}

/// What this record's codec leaves unhandled, which the coverage measure prints.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Item store",
      missing: "the premium tier an offer needs is not in the offer list, so every offer is sent with tier 0",
    ),
  ]
}
