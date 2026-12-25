//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0152 (amp_reset_result), server to client: the answer to an AMP
//// reset: the action sets it names, each of which the client empties of its
//// AMPs (a set above 3 is left alone), and one result for each, which the
//// client reads as an action set result (1 is ok); the 0x01A3 of the AMPs that
//// remain follows it; no recording and no retail capture holds this message,
//// so the layout is the reader's and is checked by round trip only. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x152` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0152

/// The body of message 0x0152, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type AmpResetResult {
  AmpResetResult(set_indices: List(Int), results: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: AmpResetResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_array("set_indices", message.set_indices, 7, 8)
  |> bit_stream.write_unsigned_array_like(
    "results",
    message.results,
    message.set_indices,
    8,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(AmpResetResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(set_indices, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    7,
    8,
  ))
  use #(results, reader) <- result.try(bit_stream.read_unsigned_array_like(
    reader,
    set_indices,
    8,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(AmpResetResult(set_indices:, results:))
}
