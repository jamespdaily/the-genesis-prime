//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x042D (group_left), server to client: the player leaves its group:
//// the group id and a reason of the GroupLib.RemoveReason values; the client
//// raises Group_Left with the reason and shows text for Kicked, VoteKicked,
//// Left, Disband, RemovedByServer and RemovedByServerForPvPFlag. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x42d` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_remove_reason.{type GroupRemoveReason}
import gleam/result

/// The message's number.
pub const message_id = 0x042D

/// The body of message 0x042D, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupLeft {
  GroupLeft(group_id: Int, reason: GroupRemoveReason)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupLeft) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("group_id", message.group_id, 64)
  |> bit_stream.write_unsigned(
    "reason",
    group_remove_reason.to_value(message.reason),
    4,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupLeft, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(group_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(reason, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  let reason = group_remove_reason.from_value(reason)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupLeft(group_id:, reason:))
}
