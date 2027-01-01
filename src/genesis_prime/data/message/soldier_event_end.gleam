//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x067C (soldier_event_end), server to client: a Soldier event ends
//// with its result, and the holdout window closes whichever event it names.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x67c` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/soldier_event_result.{type SoldierEventResult}
import gleam/result

/// The message's number.
pub const message_id = 0x067C

/// The body of message 0x067C, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type SoldierEventEnd {
  SoldierEventEnd(event_id: Int, result: SoldierEventResult)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: SoldierEventEnd) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("event_id", message.event_id, 14)
  |> bit_stream.write_unsigned(
    "result",
    soldier_event_result.to_value(message.result),
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(SoldierEventEnd, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(event_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let result = soldier_event_result.from_value(result)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(SoldierEventEnd(event_id:, result:))
}
