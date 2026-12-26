//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0688 (pending_removal_cancel), server to client: the pending
//// removal is cancelled: the client closes the removal window; an empty body.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x688` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0688

/// The body of message 0x0688, which is empty.
pub type PendingRemovalCancel {
  PendingRemovalCancel
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(_message: PendingRemovalCancel) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PendingRemovalCancel, DecodeError) {
  bit_stream.new_reader(body)
  |> bit_stream.finish_reading
  |> result.replace(PendingRemovalCancel)
}
