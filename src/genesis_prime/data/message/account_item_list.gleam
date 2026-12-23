//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x096D (account_item_list), server to client: items the account
//// inventory holds: the client adds each to its list, skipping an entry id it
//// already holds, and clears nothing first; login accepted empties the list.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x96d` names the message.

import genesis_prime/data/message/account_item_entry.{type AccountItemEntry}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x096D

/// The body of message 0x096D, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountItemList {
  AccountItemList(entries: List(AccountItemEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AccountItemList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "entries",
    message.entries,
    32,
    account_item_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountItemList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entries, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    account_item_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountItemList(entries:))
}
