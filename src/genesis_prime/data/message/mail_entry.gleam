//// A placeholder for the codec `schema.toml` generates for this record: the type is
//// the real one and the functions refuse everything.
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

/// The record's write: the codec is not written, so this writes nothing.
pub fn write(writer writer: Writer, record _record: MailEntry) -> Writer {
  writer
}

/// The record's read: the codec is not written, so this refuses every stream.
pub fn read(_reader: Reader) -> Result(#(MailEntry, Reader), DecodeError) {
  Error(bit_stream.EndOfData)
}
