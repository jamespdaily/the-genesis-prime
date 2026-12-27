//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05E1 (finder_result), server to client: a result of the group
//// finder, whose text the client prints, with the player's status. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x5e1` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/match_queue_result.{type MatchQueueResult}
import gleam/result

/// The message's number.
pub const message_id = 0x05E1

/// The body of message 0x05E1, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderResult {
  FinderResult(result: MatchQueueResult, status: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FinderResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "result",
    match_queue_result.to_value(message.result),
    6,
  )
  |> bit_stream.write_unsigned("status", message.status, 4)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 6))
  let result = match_queue_result.from_value(result)
  use #(status, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderResult(result:, status:))
}
