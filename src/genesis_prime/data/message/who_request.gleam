//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0959 (who_request), client to server: a /who search: the terms
//// the client parsed, then the group values, one per 'or' typed, each the
//// number of terms before that 'or'; a /who with no words sends no term and no
//// group value. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x959` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/who_term.{type WhoTerm}
import gleam/result

/// The message's number.
pub const message_id = 0x0959

/// The body of message 0x0959, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type WhoRequest {
  WhoRequest(terms: List(WhoTerm), group_values: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: WhoRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array("terms", message.terms, 32, who_term.write)
  |> bit_stream.write_unsigned_array(
    "group_values",
    message.group_values,
    32,
    32,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(WhoRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(terms, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    who_term.read,
  ))
  use #(group_values, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    32,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(WhoRequest(terms:, group_values:))
}
