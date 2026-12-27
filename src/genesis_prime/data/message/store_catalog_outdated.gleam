//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0989 (store_catalog_outdated), server to client: the store's
//// catalog is out of date, with an empty body: an open store window asks for
//// it again. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0x989` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0989

/// The body of message 0x0989, which is empty.
pub type StoreCatalogOutdated {
  StoreCatalogOutdated
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: StoreCatalogOutdated) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(StoreCatalogOutdated, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(StoreCatalogOutdated)
}
