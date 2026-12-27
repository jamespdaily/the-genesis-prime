//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x082E (store_history_request), client to server: the client asks
//// for the account's purchase history, each time the store's History opens.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x82e` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x082E

/// The body of message 0x082E, which is empty.
pub type StoreHistoryRequest {
  StoreHistoryRequest
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: StoreHistoryRequest) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(StoreHistoryRequest, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(StoreHistoryRequest)
}
