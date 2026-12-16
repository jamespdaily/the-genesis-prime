//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0456 (group_request_result), server to client: the result of a
//// request to join the player sent or received: a 64-bit value the handler
//// does not read, the name, a result of the GroupLib.Result values and a bit
//// the client passes on (1 for a join request); result 10 clears the pending
//// request. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x456` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/group_result.{type GroupResult}
import gleam/result

/// The message's number.
pub const message_id = 0x0456

/// The body of message 0x0456, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupRequestResult {
  GroupRequestResult(
    /// Open: What does the client use this 64-bit value for? The reader reads
    /// it and the handler does not use it.
    unread_id: Int,
    name: String,
    result: GroupResult,
    is_join: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupRequestResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("unread_id", message.unread_id, 64)
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_unsigned(
    "result",
    group_result.to_value(message.result),
    5,
  )
  |> bit_stream.write_unsigned("is_join", message.is_join, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupRequestResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(unread_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  let result = group_result.from_value(result)
  use #(is_join, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupRequestResult(unread_id:, name:, result:, is_join:))
}
