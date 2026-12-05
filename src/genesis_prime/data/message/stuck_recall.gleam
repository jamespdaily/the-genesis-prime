//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0831 (stuck_recall), client to server: the client pressed a
//// recall button of the Stuck window and started its own cast of the recall
//// spell: the action (1 the bind recall, 2 the house recall, 3 the death
//// recall) and its own id for the cast; the client waits for the server's
//// start of the cast (0x7FD) under that id. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x831` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/recall_action.{type RecallAction}
import gleam/result

/// The message's number.
pub const message_id = 0x0831

/// The body of message 0x0831, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type StuckRecall {
  StuckRecall(action: RecallAction, client_cast_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: StuckRecall) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned(
    "action",
    recall_action.to_value(message.action),
    3,
  )
  |> bit_stream.write_unsigned("client_cast_id", message.client_cast_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(StuckRecall, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(action, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  let action = recall_action.from_value(action)
  use #(client_cast_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(StuckRecall(action:, client_cast_id:))
}
