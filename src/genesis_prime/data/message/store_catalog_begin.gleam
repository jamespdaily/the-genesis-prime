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
pub fn encode(message: StoreCatalogBegin) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "categories",
    message.categories,
    32,
    store_category.write,
  )
  |> bit_stream.write_unsigned("real_currency", message.real_currency, 3)
  |> bit_stream.write_array(
    "coin_packages",
    message.coin_packages,
    32,
    store_coin_package.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(StoreCatalogBegin, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(categories, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    store_category.read,
  ))
  use #(real_currency, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(coin_packages, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    store_coin_package.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(StoreCatalogBegin(categories:, real_currency:, coin_packages:))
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
