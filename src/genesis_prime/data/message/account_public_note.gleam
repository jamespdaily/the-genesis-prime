//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x03AD (account_public_note), server to client: an account's public
//// note; the player's own or an account friend's. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x3ad` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x03AD

/// The body of message 0x03AD, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AccountPublicNote {
  AccountPublicNote(account_id: Int, note: String)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AccountPublicNote) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("account_id", message.account_id, 32)
  |> bit_stream.write_wide_text("note", message.note)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AccountPublicNote, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(account_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(note, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AccountPublicNote(account_id:, note:))
}
