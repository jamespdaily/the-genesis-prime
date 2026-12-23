//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0975 (account_item_added), server to client: one item the account
//// inventory gained: the client adds it to its list and marks it new. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x975` names the message.

import genesis_prime/data/message/account_item_entry.{type AccountItemEntry}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0975

/// The body of message 0x0975, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountItemAdded {
  AccountItemAdded(entry: AccountItemEntry)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AccountItemAdded) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> account_item_entry.write(message.entry)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountItemAdded, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entry, reader) <- result.try(account_item_entry.read(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountItemAdded(entry:))
}
