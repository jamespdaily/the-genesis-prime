//// A placeholder for the codec `schema.toml` generates for this message: the type is
//// the real one and the functions refuse everything.
////
//// Message 0x05A2 (mail_result), server to client: the result of a mail
//// action: an action number, the mail id and the result, a
//// GameLib.CodeEnumGenericError mail number when it is not 0; the client
//// raises MailResult for a result other than 0. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x5a2` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x05A2

/// The body of message 0x05A2, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type MailResult {
  MailResult(action: Int, mail_id: Int, result: Int)
}

/// The message's bytes: the codec is not written, so this refuses every message.
pub fn encode(message _message: MailResult) -> Result(BitArray, EncodeError) {
  Error(bit_stream.WrongByteCount(field: "mail_result", expected: 0, actual: 0))
}

/// The message of a body: the codec is not written, so this refuses every body.
pub fn decode(body _body: BitArray) -> Result(MailResult, DecodeError) {
  Error(bit_stream.EndOfData)
}
