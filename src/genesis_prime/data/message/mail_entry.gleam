//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one mail of the inbox as message 0x5A3
//// carries it: the id, the sender's type and identity, the subject and the
//// message, the text ids and the creature id of a system mail (0 for a
//// character's mail), the cash on delivery type and amount, the gift, the days
//// to expiry, the flags (0x2 read, 0x8 not returnable, 0x20 no expiry) and the
//// attachments. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x5a3` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/mail_attachment.{type MailAttachment}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type MailEntry {
  MailEntry(
    mail_id: Int,
    sender_type: Int,
    text_value: Int,
    subject: String,
    body: String,
    subject_text_id: Int,
    body_text_id: Int,
    creature_id: Int,
    cash_on_delivery_type: Int,
    cash_on_delivery_amount: Int,
    gift_amount: Int,
    expiry_days: Int,
    flags: Int,
    sender_realm_id: Int,
    sender_character_id: Int,
    attachments: List(MailAttachment),
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: MailEntry) -> Writer {
  writer
  |> bit_stream.write_unsigned("mail_id", record.mail_id, 64)
  |> bit_stream.write_unsigned("sender_type", record.sender_type, 32)
  |> bit_stream.write_unsigned("text_value", record.text_value, 14)
  |> bit_stream.write_wide_text("subject", record.subject)
  |> bit_stream.write_wide_text("body", record.body)
  |> bit_stream.write_unsigned("subject_text_id", record.subject_text_id, 21)
  |> bit_stream.write_unsigned("body_text_id", record.body_text_id, 21)
  |> bit_stream.write_unsigned("creature_id", record.creature_id, 18)
  |> bit_stream.write_unsigned(
    "cash_on_delivery_type",
    record.cash_on_delivery_type,
    4,
  )
  |> bit_stream.write_unsigned(
    "cash_on_delivery_amount",
    record.cash_on_delivery_amount,
    64,
  )
  |> bit_stream.write_unsigned("gift_amount", record.gift_amount, 64)
  |> bit_stream.write_float32_bits("expiry_days", record.expiry_days)
  |> bit_stream.write_unsigned("flags", record.flags, 32)
  |> bit_stream.write_unsigned("sender_realm_id", record.sender_realm_id, 14)
  |> bit_stream.write_unsigned(
    "sender_character_id",
    record.sender_character_id,
    64,
  )
  |> bit_stream.write_array(
    "attachments",
    record.attachments,
    32,
    mail_attachment.write,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(MailEntry, Reader), DecodeError) {
  use #(mail_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(sender_type, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(text_value, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(subject, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(body, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(subject_text_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    21,
  ))
  use #(body_text_id, reader) <- result.try(bit_stream.read_unsigned(reader, 21))
  use #(creature_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(cash_on_delivery_type, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    4,
  ))
  use #(cash_on_delivery_amount, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(gift_amount, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(expiry_days, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(flags, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(sender_realm_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use #(sender_character_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(attachments, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    mail_attachment.read,
  ))
  Ok(#(
    MailEntry(
      mail_id:,
      sender_type:,
      text_value:,
      subject:,
      body:,
      subject_text_id:,
      body_text_id:,
      creature_id:,
      cash_on_delivery_type:,
      cash_on_delivery_amount:,
      gift_amount:,
      expiry_days:,
      flags:,
      sender_realm_id:,
      sender_character_id:,
      attachments:,
    ),
    reader,
  ))
}
