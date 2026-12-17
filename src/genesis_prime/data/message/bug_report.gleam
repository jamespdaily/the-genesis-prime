//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0830 (bug_report), client to server: the player's bug report: the
//// BugSubcategory row the player chose (0 when the caller gave none), the
//// selected unit's id (0 for none), the quest's id (0 for none) and the
//// description; the client expects no answer, and its code caps the
//// description at nothing (the stock bug window disables its button above 500
//// characters). Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x830` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0830

/// The body of message 0x0830, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type BugReport {
  BugReport(
    subcategory_id: Int,
    unit_id: Int,
    quest_id: Int,
    description: String,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: BugReport) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("subcategory_id", message.subcategory_id, 16)
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned("quest_id", message.quest_id, 32)
  |> bit_stream.write_wide_text("description", message.description)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(BugReport, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(subcategory_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    16,
  ))
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(quest_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(description, reader) <- result.try(bit_stream.read_wide_text(reader))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(BugReport(subcategory_id:, unit_id:, quest_id:, description:))
}
