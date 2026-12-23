//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0839 (account_item_take_request), client to server: the client's
//// take of one item from the account inventory, by the entry id the server
//// gave it in 0x96D or 0x975. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x839` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0839

/// The body of message 0x0839, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountItemTakeRequest {
  AccountItemTakeRequest(entry_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: AccountItemTakeRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("entry_id", message.entry_id, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountItemTakeRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entry_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountItemTakeRequest(entry_id:))
}
