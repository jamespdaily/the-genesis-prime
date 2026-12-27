//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x082A (store_purchase), client to server: the client buys one
//// store offer for its own character. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x82a` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x082A

/// The body of message 0x082A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type StorePurchase {
  StorePurchase(
    offer_id: Int,
    account_currency_type_id: Int,
    price: Int,
    language_number: Int,
    category_id: Int,
    realm_id: Int,
    character_id: Int,
    quantity: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: StorePurchase) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("offer_id", message.offer_id, 32)
  |> bit_stream.write_unsigned(
    "account_currency_type_id",
    message.account_currency_type_id,
    5,
  )
  |> bit_stream.write_float32_bits("price", message.price)
  |> bit_stream.write_unsigned("language_number", message.language_number, 14)
  |> bit_stream.write_unsigned("category_id", message.category_id, 32)
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_unsigned("quantity", message.quantity, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(StorePurchase, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(offer_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(account_currency_type_id, reader) <- result.try(
    bit_stream.read_unsigned(reader, 5),
  )
  use #(price, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(language_number, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(category_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(quantity, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(StorePurchase(
    offer_id:,
    account_currency_type_id:,
    price:,
    language_number:,
    category_id:,
    realm_id:,
    character_id:,
    quantity:,
  ))
}
