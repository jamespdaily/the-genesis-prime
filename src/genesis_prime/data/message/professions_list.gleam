//// Stub of the generated module of message 0x0856; the generated module
//// replaces it. It writes and reads nothing yet.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/discovered_schematic.{type DiscoveredSchematic}
import genesis_prime/data/message/profession_entry.{type ProfessionEntry}

/// The message's number.
pub const message_id = 0x0856

/// The body of message 0x0856, its fields in wire order.
pub type ProfessionsList {
  ProfessionsList(
    professions: List(ProfessionEntry),
    learned_schematic2_ids: List(Int),
    discovered: List(DiscoveredSchematic),
    flag_words: List(Int),
    relearn_seconds: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: ProfessionsList) -> Result(BitArray, EncodeError) {
  Error(bit_stream.WrongByteCount(field: "professions", expected: 0, actual: 0))
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(ProfessionsList, DecodeError) {
  Error(bit_stream.EndOfData)
}
