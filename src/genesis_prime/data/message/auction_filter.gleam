//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A union inside a message body: one filter of an auction search: the kind in
//// 3 bits picks its body. Its variants are listed in `schema.toml` with the
//// client's evidence, and the fact file's `0x14009a620` names the union.

import genesis_prime/data/message/auction_filter_buyout_max.{
  type AuctionFilterBuyoutMax,
}
import genesis_prime/data/message/auction_filter_equippable.{
  type AuctionFilterEquippable,
}
import genesis_prime/data/message/auction_filter_level.{type AuctionFilterLevel}
import genesis_prime/data/message/auction_filter_property_max.{
  type AuctionFilterPropertyMax,
}
import genesis_prime/data/message/auction_filter_property_min.{
  type AuctionFilterPropertyMin,
}
import genesis_prime/data/message/auction_filter_quality.{
  type AuctionFilterQuality,
}
import genesis_prime/data/message/auction_filter_rune_slot.{
  type AuctionFilterRuneSlot,
}
import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/pair
import gleam/result

/// One item of the union: its first 3 bits are its kind, which picks the
/// variant, and the variant's record reads them again as its first field. A
/// kind no variant has is refused.
pub type AuctionFilter {
  /// Kind 0, read by `auction_filter_property_min`. The fact file's
  /// `0x14009a620` names the kind.
  PropertyMin(AuctionFilterPropertyMin)
  /// Kind 1, read by `auction_filter_property_max`. The fact file's
  /// `0x14009a620` names the kind.
  PropertyMax(AuctionFilterPropertyMax)
  /// Kind 2, read by `auction_filter_level`. The fact file's `0x14009a620`
  /// names the kind.
  Level(AuctionFilterLevel)
  /// Kind 3, read by `auction_filter_quality`. The fact file's `0x14009a620`
  /// names the kind.
  Quality(AuctionFilterQuality)
  /// Kind 4, read by `auction_filter_rune_slot`. The fact file's `0x14009a620`
  /// names the kind.
  RuneSlot(AuctionFilterRuneSlot)
  /// Kind 5, read by `auction_filter_buyout_max`. The fact file's `0x14009a620`
  /// names the kind.
  BuyoutMax(AuctionFilterBuyoutMax)
  /// Kind 6, read by `auction_filter_equippable`. The fact file's `0x14009a620`
  /// names the kind.
  Equippable(AuctionFilterEquippable)
}

/// Writes the variant's record to the stream.
pub fn write(writer writer: Writer, record record: AuctionFilter) -> Writer {
  case record {
    PropertyMin(variant) -> auction_filter_property_min.write(writer, variant)
    PropertyMax(variant) -> auction_filter_property_max.write(writer, variant)
    Level(variant) -> auction_filter_level.write(writer, variant)
    Quality(variant) -> auction_filter_quality.write(writer, variant)
    RuneSlot(variant) -> auction_filter_rune_slot.write(writer, variant)
    BuyoutMax(variant) -> auction_filter_buyout_max.write(writer, variant)
    Equippable(variant) -> auction_filter_equippable.write(writer, variant)
  }
}

/// Reads the item from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(AuctionFilter, Reader), DecodeError) {
  use kind <- result.try(bit_stream.peek_unsigned(reader, 3))
  case kind {
    0 ->
      reader
      |> auction_filter_property_min.read
      |> result.map(pair.map_first(_, PropertyMin))
    1 ->
      reader
      |> auction_filter_property_max.read
      |> result.map(pair.map_first(_, PropertyMax))
    2 ->
      reader
      |> auction_filter_level.read
      |> result.map(pair.map_first(_, Level))
    3 ->
      reader
      |> auction_filter_quality.read
      |> result.map(pair.map_first(_, Quality))
    4 ->
      reader
      |> auction_filter_rune_slot.read
      |> result.map(pair.map_first(_, RuneSlot))
    5 ->
      reader
      |> auction_filter_buyout_max.read
      |> result.map(pair.map_first(_, BuyoutMax))
    6 ->
      reader
      |> auction_filter_equippable.read
      |> result.map(pair.map_first(_, Equippable))
    _ -> Error(bit_stream.UnexpectedValue(field: "auction_filter", value: kind))
  }
}
