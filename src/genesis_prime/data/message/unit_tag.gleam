//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x093E (unit_tag), server to client: who tagged a unit: the unit,
//// the tagging unit and a group; the client sets the unit's tagger from them
//// (SetUnitTagger), does nothing for an unknown unit or its own, and clears
//// the tag when both ids are 0. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `0x140097f70` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x093E

/// The body of message 0x093E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type UnitTag {
  UnitTag(unit_id: Int, tagger_unit_id: Int, group_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: UnitTag) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unit_id", message.unit_id, 32)
  |> bit_stream.write_unsigned("tagger_unit_id", message.tagger_unit_id, 32)
  |> bit_stream.write_unsigned("group_id", message.group_id, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(UnitTag, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unit_id, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(tagger_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(UnitTag(unit_id:, tagger_unit_id:, group_id:))
}
