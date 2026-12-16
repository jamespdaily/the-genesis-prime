//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0122 (mail_open), client to server: the client opened mail it
//// held unread: the ids of the mail, each once. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x122` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0122

/// The body of message 0x0122, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type MailOpen {
  MailOpen(mail_ids: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: MailOpen) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_array("mail_ids", message.mail_ids, 32, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(MailOpen, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(mail_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    32,
    64,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(MailOpen(mail_ids:))
}
