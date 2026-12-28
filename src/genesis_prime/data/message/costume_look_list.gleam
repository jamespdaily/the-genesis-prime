//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x025A (costume_look_list), server to client: every look the
//// account has unlocked, which replaces what the client held. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x25a` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x025A

/// The body of message 0x025A, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CostumeLookList {
  CostumeLookList(item2_ids: List(Int))
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CostumeLookList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_array("item2_ids", message.item2_ids, 16, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CostumeLookList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(item2_ids, reader) <- result.try(bit_stream.read_unsigned_array(
    reader,
    16,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CostumeLookList(item2_ids:))
}
