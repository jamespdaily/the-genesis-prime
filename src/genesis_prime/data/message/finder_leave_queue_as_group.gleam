//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05B6 (finder_leave_queue_as_group), client to server: the group
//// leaves the queue of one match type, which its leader sends. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x5b6` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/match_type.{type MatchType}
import gleam/result

/// The message's number.
pub const message_id = 0x05B6

/// The body of message 0x05B6, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderLeaveQueueAsGroup {
  FinderLeaveQueueAsGroup(match_type: MatchType)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: FinderLeaveQueueAsGroup,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "match_type",
    match_type.to_value(message.match_type),
    5,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderLeaveQueueAsGroup, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(match_type, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  let match_type = match_type.from_value(match_type)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderLeaveQueueAsGroup(match_type:))
}
