//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x039B (account_set_display_name), client to server: the client
//// sets the player's account display name, after it has checked it against
//// text rule 18. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x39b` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x039B

/// The body of message 0x039B, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountSetDisplayName {
  AccountSetDisplayName(name: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AccountSetDisplayName) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountSetDisplayName, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountSetDisplayName(name:))
}
