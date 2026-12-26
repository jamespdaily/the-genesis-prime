//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0125 (mail_take_all), client to server: the client takes
//// everything from the mails it names: the ids of the mail and the nearest
//// mailbox's unit id (0 when none is near). Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x125` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0125

/// The body of message 0x0125, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type MailTakeAll {
  MailTakeAll(mail_ids: List(Int), mailbox_unit_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: MailTakeAll) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_array("mail_ids", message.mail_ids, 32, 64)
  |> bit_stream.write_unsigned("mailbox_unit_id", message.mailbox_unit_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(MailTakeAll, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(mail_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    32,
    64,
  ))
  use #(mailbox_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(MailTakeAll(mail_ids:, mailbox_unit_id:))
}
