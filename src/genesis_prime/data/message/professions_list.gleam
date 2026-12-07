//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0856 (professions_list), server to client: the character's
//// tradeskills at login, replacing the whole list the client held: for each
//// profession record the client makes an entry (id, experience, the active
//// flag, and the tier it measures from the experience, 0x1405e4cd0) and learns
//// for itself every recipe of that tradeskill with flags bit 0 and a tier up
//// to the measured one, active or not; it then appends each listed learned id
//// (an id with no TradeskillSchematic2 row is skipped, and an id it already
//// learned is listed twice), takes the discovered entries and the bit array,
//// and sets its relearn timer to the last value in seconds, or clears it at 0.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x856` names the message.

import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/discovered_schematic.{type DiscoveredSchematic}
import genesis_prime/data/message/profession_entry.{type ProfessionEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x0856

/// The body of message 0x0856, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ProfessionsList {
  ProfessionsList(
    professions: List(ProfessionEntry),
    learned_schematic2_ids: List(Int),
    discovered: List(DiscoveredSchematic),
    /// Open: What does a set bit mark for the player? The client tests bit i &
    /// 31 of word i >> 5 for the learned id at position i and sets a bit in the
    /// entry's list at +0x78, and it never compares the position with the
    /// array's length, so the server sends ceil(m / 32) zero words for m listed
    /// ids.
    flag_words: List(Int),
    relearn_seconds: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ProfessionsList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "professions",
    message.professions,
    32,
    profession_entry.write,
  )
  |> bit_stream.write_unsigned_array(
    "learned_schematic2_ids",
    message.learned_schematic2_ids,
    32,
    32,
  )
  |> bit_stream.write_array(
    "discovered",
    message.discovered,
    32,
    discovered_schematic.write,
  )
  |> bit_stream.write_unsigned_array("flag_words", message.flag_words, 32, 32)
  |> bit_stream.write_unsigned("relearn_seconds", message.relearn_seconds, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ProfessionsList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(professions, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    profession_entry.read,
  ))
  use #(learned_schematic2_ids, reader) <- result.try(
    bit_stream.read_unsigned_array(reader, 32, 32),
  )
  use #(discovered, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    discovered_schematic.read,
  ))
  use #(flag_words, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    32,
    32,
  ))
  use #(relearn_seconds, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ProfessionsList(
    professions:,
    learned_schematic2_ids:,
    discovered:,
    flag_words:,
    relearn_seconds:,
  ))
}

/// What this message's codec leaves unhandled, which the coverage measure prints.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Tradeskill login list",
      missing: "the discovered entries and the relearn time: the server sends no discovered entry and a time of 0, since the store holds neither",
    ),
    gap.Entry(
      area: "Tradeskill login list",
      missing: "the bit array: what a set bit marks for the player is not read; the client reads one word of it for each 32 listed learned ids with no check of its length (0x1405e4cd0.flag_words), so the server sends ceil(m / 32) zero words for m listed ids",
    ),
    gap.Entry(
      area: "Tradeskill login list",
      missing: "the client's failure on a body shorter than its reader expects: its own run of the reader, which read the 164-byte body back to every value, had 72 zero bytes after the stream and never reached that path",
    ),
  ]
}
