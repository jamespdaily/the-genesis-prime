//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00AF (achievement_update), server to client: the change of the
//// character's achievement entries: the client sets each entry's two words and
//// completion time whole, or deletes the entry when `remove` is 1; a nonzero
//// completion time raises AchievementGranted and adds the points, each time it
//// is sent, and unlike 0x00AE the handler raises the update events and may
//// show the toast (0x140643f00). Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0xaf` names the message.

import genesis_prime/data/message/achievement_entry.{type AchievementEntry}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x00AF

/// The body of message 0x00AF, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AchievementUpdate {
  AchievementUpdate(remove: Int, entries: List(AchievementEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AchievementUpdate) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("remove", message.remove, 1)
  |> bit_stream.write_array(
    "entries",
    message.entries,
    32,
    achievement_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AchievementUpdate, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(remove, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(entries, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    achievement_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AchievementUpdate(remove:, entries:))
}
