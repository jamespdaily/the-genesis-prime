//// A placeholder for the codec `schema.toml` generates for this message: the type is
//// the real one and the functions refuse everything.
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

/// The message's bytes: the codec is not written, so this refuses every message.
pub fn encode(message _message: MailSend) -> Result(BitArray, EncodeError) {
  Error(bit_stream.WrongByteCount(field: "mail_send", expected: 0, actual: 0))
}

/// The message of a body: the codec is not written, so this refuses every body.
pub fn decode(body _body: BitArray) -> Result(MailSend, DecodeError) {
  Error(bit_stream.EndOfData)
}
