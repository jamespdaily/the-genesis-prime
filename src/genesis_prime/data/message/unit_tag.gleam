//// Placeholder for message 0x093E (unit_tag): the next commit replaces it with the file
//// `tools/generate_messages` writes from `schema.toml`.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x093e

/// The body of message 0x093E, its fields in wire order.
pub type UnitTag {
  UnitTag(unit_id: Int, tagger_unit_id: Int, group_id: Int)
}

/// Not written yet.
pub fn encode(_message: UnitTag) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

/// Not written yet.
pub fn decode(_body: BitArray) -> Result(UnitTag, DecodeError) {
  Error(bit_stream.EndOfData)
}
