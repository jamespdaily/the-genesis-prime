//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05F9 (finder_queue_random_as_group), client to server: a group's
//// queue for a match type that names no map, which its leader sends. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x5f9` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/match_type.{type MatchType}
import gleam/result

/// The message's number.
pub const message_id = 0x05F9

/// The body of message 0x05F9, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderQueueRandomAsGroup {
  FinderQueueRandomAsGroup(match_type: MatchType, queue_flags: Int, roles: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: FinderQueueRandomAsGroup,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "match_type",
    match_type.to_value(message.match_type),
    5,
  )
  |> bit_stream.write_unsigned("queue_flags", message.queue_flags, 32)
  |> bit_stream.write_unsigned("roles", message.roles, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderQueueRandomAsGroup, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(match_type, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  let match_type = match_type.from_value(match_type)
  use #(queue_flags, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(roles, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderQueueRandomAsGroup(match_type:, queue_flags:, roles:))
}
