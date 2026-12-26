//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x098B (store_catalog_offers), server to client: part of a store
//// catalog: offer groups, which the client adds to the catalog it is taking.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x98b` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/store_offer_group.{type StoreOfferGroup}
import gleam/result

/// The message's number.
pub const message_id = 0x098B

/// The body of message 0x098B, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type StoreCatalogOffers {
  StoreCatalogOffers(groups: List(StoreOfferGroup))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: StoreCatalogOffers) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "groups",
    message.groups,
    32,
    store_offer_group.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(StoreCatalogOffers, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(groups, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    store_offer_group.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(StoreCatalogOffers(groups:))
}
