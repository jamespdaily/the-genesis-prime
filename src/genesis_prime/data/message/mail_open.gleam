//// A placeholder for the codec `schema.toml` generates for this message: the type is
//// the real one and the functions refuse everything.
////
//// Message 0x0122 (mail_open), client to server: the client opened mail it
//// held unread: the ids of the mail, each once. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x122` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0122

/// The body of message 0x0122, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type MailOpen {
  MailOpen(mail_ids: List(Int))
}

/// The message's bytes: the codec is not written, so this refuses every message.
pub fn encode(message _message: MailOpen) -> Result(BitArray, EncodeError) {
  Error(bit_stream.WrongByteCount(field: "mail_open", expected: 0, actual: 0))
}

/// The message of a body: the codec is not written, so this refuses every body.
pub fn decode(body _body: BitArray) -> Result(MailOpen, DecodeError) {
  Error(bit_stream.EndOfData)
}
