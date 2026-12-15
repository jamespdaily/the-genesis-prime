//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0981 (generic_unlock_list), server to client: the
//// GenericUnlockEntry ids the account holds; the client marks each as held and
//// ignores an id with no row, and an empty list changes nothing. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x981` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0981

/// The body of message 0x0981, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GenericUnlockList {
  GenericUnlockList(entry_ids: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GenericUnlockList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_array("entry_ids", message.entry_ids, 32, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GenericUnlockList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entry_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    32,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GenericUnlockList(entry_ids:))
}
