//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x014E (chair_sit_request), client to server: the client asks to
//// sit in a chair it clicked: the chair's unit id and a bit that is always 0
//// (the writer sends the word != 0, and its one sender always has the word 0),
//// so the server answers with message 0x08CF. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x14e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x014E

/// The body of message 0x014E, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChairSitRequest {
  ChairSitRequest(chair_unit_id: Int, always_zero: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ChairSitRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("chair_unit_id", message.chair_unit_id, 32)
  |> bit_stream.write_unsigned("always_zero", message.always_zero, 9)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChairSitRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(chair_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(always_zero, reader) <- result.try(bit_stream.read_unsigned(reader, 9))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChairSitRequest(chair_unit_id:, always_zero:))
}
