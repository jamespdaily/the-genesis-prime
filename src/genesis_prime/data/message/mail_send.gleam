//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0168 (mail_send), client to server: the client sends a mail: the
//// recipient's name and realm name, the subject and the message, the gift
//// amount and the cash on delivery amount (the plain path sends only the
//// first, so a plain mail has a second amount of 0), the delivery speed (0 to
//// 3), the unit id of the mailbox the player stands at (0 without attachments)
//// and ten 64-bit item ids (80 raw bytes, unused ones 0); the client checks
//// that the recipient name passes text rule 0 and its compose window that the
//// subject and the message are not empty. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x168` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0168

/// The body of message 0x0168, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type MailSend {
  MailSend(
    recipient_name: String,
    recipient_realm_name: String,
    subject: String,
    body: String,
    gift_amount: Int,
    cash_on_delivery_amount: Int,
    delivery_speed: Int,
    mailbox_unit_id: Int,
    item_ids: BitArray,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: MailSend) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_wide_text("recipient_name", message.recipient_name)
  |> bit_stream.write_wide_text(
    "recipient_realm_name",
    message.recipient_realm_name,
  )
  |> bit_stream.write_wide_text("subject", message.subject)
  |> bit_stream.write_wide_text("body", message.body)
  |> bit_stream.write_unsigned("gift_amount", message.gift_amount, 64)
  |> bit_stream.write_unsigned(
    "cash_on_delivery_amount",
    message.cash_on_delivery_amount,
    64,
  )
  |> bit_stream.write_unsigned("delivery_speed", message.delivery_speed, 2)
  |> bit_stream.write_unsigned("mailbox_unit_id", message.mailbox_unit_id, 32)
  |> bit_stream.write_raw_bytes("item_ids", message.item_ids, 80)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(MailSend, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(recipient_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(recipient_realm_name, reader) <- result.try(bit_stream.read_wide_text(
    reader,
  ))
  use #(subject, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(body, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(gift_amount, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(cash_on_delivery_amount, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(delivery_speed, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    2,
  ))
  use #(mailbox_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(item_ids, reader) <- result.try(bit_stream.read_raw_bytes(reader, 80))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(MailSend(
    recipient_name:,
    recipient_realm_name:,
    subject:,
    body:,
    gift_amount:,
    cash_on_delivery_amount:,
    delivery_speed:,
    mailbox_unit_id:,
    item_ids:,
  ))
}
