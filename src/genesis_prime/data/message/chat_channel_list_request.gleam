//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01D2 (chat_channel_list_request), client to server: the client
//// asks for the member list of a chat channel it holds. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x1d2` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x01D2

/// The body of message 0x01D2, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChatChannelListRequest {
  ChatChannelListRequest(channel_type: Int, channel_id: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: ChatChannelListRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("channel_type", message.channel_type, 14)
  |> bit_stream.write_unsigned("channel_id", message.channel_id, 64)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChatChannelListRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(channel_type, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(channel_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChatChannelListRequest(channel_type:, channel_id:))
}
