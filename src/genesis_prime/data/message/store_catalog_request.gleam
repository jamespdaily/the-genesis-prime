//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x082D (store_catalog_request), client to server: the client asks
//// for the store catalog, after its login and when the store window asks
//// again, with the language number of its text file. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x82d` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x082D

/// The body of message 0x082D, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type StoreCatalogRequest {
  StoreCatalogRequest(language_number: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: StoreCatalogRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("language_number", message.language_number, 14)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(StoreCatalogRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(language_number, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(StoreCatalogRequest(language_number:))
}
