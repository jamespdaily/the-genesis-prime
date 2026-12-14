//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x079E (premium_lockbox_key_request), client to server: the
//// client's claim of the premium lockbox key; its body is empty, and the
//// server logs it as unhandled. Its fields are listed in `schema.toml` with
//// the client's evidence, and the fact file's `opcode.0x79e` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x079E

/// The body of message 0x079E, which is empty.
pub type PremiumLockboxKeyRequest {
  PremiumLockboxKeyRequest
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  _message: PremiumLockboxKeyRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PremiumLockboxKeyRequest, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(PremiumLockboxKeyRequest)
}
