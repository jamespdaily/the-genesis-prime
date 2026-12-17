//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x095A (who_response), server to client: the /who answer: the
//// players found, then the result; the Who window keeps the list only for the
//// results OK and Partial. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x95a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/who_entry.{type WhoEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x095A

/// The body of message 0x095A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type WhoResponse {
  WhoResponse(
    entries: List(WhoEntry),
    /// Open: Which number is each GameLib.CodeEnumWhoResult name (OK, Partial,
    /// UnderCooldown)? The client keeps the list for OK and Partial and the
    /// numbers are not read (lua.GameLib.CodeEnumWhoResult); the server sends
    /// 0, 1 and 2 as its own guess.
    result: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: WhoResponse) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array("entries", message.entries, 32, who_entry.write)
  |> bit_stream.write_unsigned("result", message.result, 2)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(WhoResponse, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entries, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    who_entry.read,
  ))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(WhoResponse(entries:, result:))
}
