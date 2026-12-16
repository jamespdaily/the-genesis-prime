//// A placeholder for the codec `schema.toml` generates for this message: the type is
//// the real one and the functions refuse everything.
////
//// Message 0x05A3 (mail_inbox), server to client: mail for the inbox: a flag
//// that the mail is new (the client raises its new-mail event with it) and the
//// mail; the client adds each mail whose id it does not hold and ignores one
//// it holds. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x5a3` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/mail_entry.{type MailEntry}

/// The message's number.
pub const message_id = 0x05A3

/// The body of message 0x05A3, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type MailInbox {
  MailInbox(new_mail: Int, mails: List(MailEntry))
}

/// The message's bytes: the codec is not written, so this refuses every message.
pub fn encode(message _message: MailInbox) -> Result(BitArray, EncodeError) {
  Error(bit_stream.WrongByteCount(field: "mail_inbox", expected: 0, actual: 0))
}

/// The message of a body: the codec is not written, so this refuses every body.
pub fn decode(body _body: BitArray) -> Result(MailInbox, DecodeError) {
  Error(bit_stream.EndOfData)
}
