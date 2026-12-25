//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01BF (chat_channel_left), server to client: takes a chat channel
//// from the client: the channel and why (0 a plain leave, 1 kicked, 2 banned).
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `opcode.0x1bf` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x01BF

/// The body of message 0x01BF, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChatChannelLeft {
  ChatChannelLeft(channel_type: Int, channel_id: Int, reason: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ChatChannelLeft) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("channel_type", message.channel_type, 13)
  |> bit_stream.write_unsigned("channel_id", message.channel_id, 64)
  |> bit_stream.write_unsigned("reason", message.reason, 2)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChatChannelLeft, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(channel_type, reader) <- result.try(bit_stream.read_unsigned(reader, 13))
  use #(channel_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(reason, reader) <- result.try(bit_stream.read_unsigned(reader, 2))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChatChannelLeft(channel_type:, channel_id:, reason:))
}
