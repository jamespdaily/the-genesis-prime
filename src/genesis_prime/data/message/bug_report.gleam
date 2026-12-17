//// A placeholder for the codec `schema.toml` generates for this message: the type is
//// the real one and the functions refuse everything.
////
//// Message 0x0830 (bug_report), client to server: the client reports a bug: the
//// bug subcategory id (a BugSubcategory row, 0 when none is chosen), the unit id
//// of the selected unit (0 for none), the quest id (0 for none) and the
//// description, a wide text. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x830` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0830

/// The body of message 0x0830, its fields in wire order.
pub type BugReport {
  BugReport(
    subcategory_id: Int,
    unit_id: Int,
    quest_id: Int,
    description: String,
  )
}

/// The message's bytes: the codec is not written, so this refuses every message.
pub fn encode(message _message: BugReport) -> Result(BitArray, EncodeError) {
  Error(bit_stream.WrongByteCount(field: "bug_report", expected: 0, actual: 0))
}

/// The message of a body: the codec is not written, so this refuses every body.
pub fn decode(body _body: BitArray) -> Result(BugReport, DecodeError) {
  Error(bit_stream.EndOfData)
}
