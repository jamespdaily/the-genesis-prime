//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0987 (store_catalog_end), server to client: the end of a store
//// catalog, with an empty body: the client links it and marks the store ready.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x987` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0987

/// The body of message 0x0987, which is empty.
pub type StoreCatalogEnd {
  StoreCatalogEnd
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(__message: StoreCatalogEnd) -> Result(BitArray, EncodeError) {
  panic as "the store codec is a stub"
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(_body: BitArray) -> Result(StoreCatalogEnd, DecodeError) {
  panic as "the store codec is a stub"
}
