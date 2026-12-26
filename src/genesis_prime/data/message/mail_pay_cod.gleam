//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0123 (mail_pay_cod), client to server: the client pays the cash
//// on delivery of a mail: the mail id and the nearest mailbox's unit id (0
//// when none is near). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x123` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0123

/// The body of message 0x0123, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type MailPayCod {
  MailPayCod(mail_id: Int, mailbox_unit_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: MailPayCod) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("mail_id", message.mail_id, 64)
  |> bit_stream.write_unsigned("mailbox_unit_id", message.mailbox_unit_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(MailPayCod, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(mail_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(mailbox_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(MailPayCod(mail_id:, mailbox_unit_id:))
}
