//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x07CA (reward_rotation), server to client: the reward rotations:
//// the client files each entry under its content id, sets its content type's
//// expiry to now plus the entry's days, drops filed entries whose end has
//// passed and raises RewardRotationsUpdated; the type 10 reward of a quest
//// lists the essence of the filed kind 2 entries of its zone's content
//// (opcode.0x7ca, opcode.0x7ca.row_id). Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x7ca` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/reward_rotation_entry.{
  type RewardRotationEntry,
}
import gleam/result

/// The message's number.
pub const message_id = 0x07CA

/// The body of message 0x07CA, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type RewardRotation {
  RewardRotation(entries: List(RewardRotationEntry))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: RewardRotation) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "entries",
    message.entries,
    32,
    reward_rotation_entry.write,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(RewardRotation, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entries, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    reward_rotation_entry.read,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(RewardRotation(entries:))
}
