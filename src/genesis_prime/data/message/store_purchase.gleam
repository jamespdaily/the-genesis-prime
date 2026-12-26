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
pub fn encode(_message: StorePurchase) -> Result(BitArray, EncodeError) {
  panic as "the store codec is a stub"
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(StorePurchase, DecodeError) {
  panic as "the store codec is a stub"
}
