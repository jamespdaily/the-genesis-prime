//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0828 (store_purchase_for_character), client to server: the client
//// buys one store offer for another character, named by its ids or by its
//// name. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x828` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0828

/// The body of message 0x0828, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type StorePurchaseForCharacter {
  StorePurchaseForCharacter(
    offer_id: Int,
    account_currency_type_id: Int,
    price: Int,
    language_number: Int,
    category_id: Int,
    realm_id: Int,
    character_id: Int,
    quantity: Int,
    unset_word: Int,
    recipient_realm_id: Int,
    recipient_character_id: Int,
    recipient_name: String,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: StorePurchaseForCharacter,
) -> Result(BitArray, EncodeError) {
  panic as "the store codec is a stub"
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(
  body: BitArray,
) -> Result(StorePurchaseForCharacter, DecodeError) {
  panic as "the store codec is a stub"
}
