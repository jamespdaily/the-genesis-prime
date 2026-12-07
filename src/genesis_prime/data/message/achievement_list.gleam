//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00AE (achievement_list), server to client: the character's
//// achievements at login: for each entry the client sets the entry's two words
//// and completion time and adds the points of a completed one, but only for an
//// id that has an Achievement row (0x140643f00); it raises no event, shows no
//// toast and removes no entry it already holds, so it overwrites the empty
//// entries 0x025E made. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0xae` names the message.

import genesis_prime/data/gap
import genesis_prime/data/message/achievement_entry.{type AchievementEntry}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00AE

/// The body of message 0x00AE, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AchievementList {
  AchievementList(entries: List(AchievementEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AchievementList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "entries",
    message.entries,
    32,
    achievement_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AchievementList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entries, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    achievement_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AchievementList(entries:))
}

/// What this message's codec leaves unhandled, which the coverage measure prints.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Achievement login list",
      missing: "the order of the send and of the entries: the client does not read the order of the entries (it sets each by id), and whether the list must follow 0x025E's seeding is not read (opcode.0xae); the server sends it right after 0x025E, with the entries in ascending id order",
    ),
  ]
}
