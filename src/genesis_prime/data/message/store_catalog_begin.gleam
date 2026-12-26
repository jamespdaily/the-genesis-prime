//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0988 (store_catalog_begin), server to client: the start of a
//// store catalog: the client empties its store, keeps these categories and
//// coin packages, and takes offers until the end message. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x988` names the message.

import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/store_category.{type StoreCategory}
import genesis_prime/data/message/store_coin_package.{type StoreCoinPackage}
import gleam/result

/// The message's number.
pub const message_id = 0x0988

/// The body of message 0x0988, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type StoreCatalogBegin {
  StoreCatalogBegin(
    categories: List(StoreCategory),
    /// Open: Which real currency does each value of the 3 bits stand for? The
    /// server lists no coin package and sends 0.
    real_currency: Int,
    coin_packages: List(StoreCoinPackage),
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: StoreCatalogBegin) -> Result(BitArray, EncodeError) {
  panic as "the store codec is a stub"
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(StoreCatalogBegin, DecodeError) {
  panic as "the store codec is a stub"
}

/// What this message's codec leaves unhandled, which the coverage measure prints.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Item store",
      missing: "no coin package for real money is listed, and the real currency is sent as 0",
    ),
  ]
}
