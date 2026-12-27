//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x098E (store_purchase_history), server to client: the account's
//// purchase history: the client replaces the whole history it holds, and keeps
//// the rows in the order sent. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x98e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/store_purchase_row.{type StorePurchaseRow}
import gleam/result

/// The message's number.
pub const message_id = 0x098E

/// The body of message 0x098E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type StorePurchaseHistory {
  StorePurchaseHistory(purchases: List(StorePurchaseRow))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: StorePurchaseHistory) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "purchases",
    message.purchases,
    32,
    store_purchase_row.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(StorePurchaseHistory, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(purchases, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    store_purchase_row.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(StorePurchaseHistory(purchases:))
}
