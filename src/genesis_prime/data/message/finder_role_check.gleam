//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05F1 (finder_role_check), server to client: a role check starts:
//// the client shows its role window. Its fields are listed in `schema.toml`
//// with the client's evidence, and the fact file's `opcode.0x5f1` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x05F1

/// The body of message 0x05F1, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type FinderRoleCheck {
  FinderRoleCheck(must_choose_role: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: FinderRoleCheck) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("must_choose_role", message.must_choose_role, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(FinderRoleCheck, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(must_choose_role, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(FinderRoleCheck(must_choose_role:))
}
