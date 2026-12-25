//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01BB (chat_channel_join_failed), server to client: a join request
//// was refused: the channel's type and the name asked for, and why. Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x1bb` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/chat_channel_result.{type ChatChannelResult}
import gleam/result

/// The message's number.
pub const message_id = 0x01BB

/// The body of message 0x01BB, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChatChannelJoinFailed {
  ChatChannelJoinFailed(
    channel_type: Int,
    name: String,
    result: ChatChannelResult,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: ChatChannelJoinFailed) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("channel_type", message.channel_type, 13)
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_unsigned(
    "result",
    chat_channel_result.to_value(message.result),
    5,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChatChannelJoinFailed, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(channel_type, reader) <- result.try(bit_stream.read_unsigned(reader, 13))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 5))
  let result = chat_channel_result.from_value(result)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChatChannelJoinFailed(channel_type:, name:, result:))
}
