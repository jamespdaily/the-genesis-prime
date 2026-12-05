//// Message 0x0831 (stuck_recall), client to server: a press of one of the Stuck window's
//// recall buttons. The codec is a stub until `schema.toml` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/recall_action.{type RecallAction}
import gleam/result

/// The message's number.
pub const message_id = 0x0831

/// The body of message 0x0831, its fields in wire order.
pub type StuckRecall {
  StuckRecall(action: RecallAction, client_cast_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be written.
pub fn encode(message: StuckRecall) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("client_cast_id", message.client_cast_id, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(StuckRecall, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(client_cast_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(StuckRecall(action: recall_action.Other(0), client_cast_id:))
}
