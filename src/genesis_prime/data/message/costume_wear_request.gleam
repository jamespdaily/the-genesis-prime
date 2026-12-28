//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0256 (costume_wear_request), client to server: the client wears a
//// costume: its index, -1 as 32 bits for none. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x256` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0256

/// The body of message 0x0256, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CostumeWearRequest {
  CostumeWearRequest(index: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CostumeWearRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("index", message.index, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CostumeWearRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CostumeWearRequest(index:))
}
