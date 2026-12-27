//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05DC (finder_match_left), server to client: the player left its
//// match. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x5dc` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/match_type.{type MatchType}
import gleam/result

/// The message's number.
pub const message_id = 0x05DC

/// The body of message 0x05DC, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderMatchLeft {
  FinderMatchLeft(match_type: MatchType)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FinderMatchLeft) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "match_type",
    match_type.to_value(message.match_type),
    5,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderMatchLeft, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(match_type, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  let match_type = match_type.from_value(match_type)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderMatchLeft(match_type:))
}
