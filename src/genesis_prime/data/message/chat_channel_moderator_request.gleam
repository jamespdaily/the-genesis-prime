//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01CD (chat_channel_moderator_request), client to server: the
//// client asks to make a member of a chat channel it holds a moderator (1) or
//// a plain member (0). Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x1cd` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x01CD

/// The body of message 0x01CD, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChatChannelModeratorRequest {
  ChatChannelModeratorRequest(
    channel_type: Int,
    channel_id: Int,
    character_name: String,
    moderator: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: ChatChannelModeratorRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("channel_type", message.channel_type, 14)
  |> bit_stream.write_unsigned("channel_id", message.channel_id, 64)
  |> bit_stream.write_wide_text("character_name", message.character_name)
  |> bit_stream.write_unsigned("moderator", message.moderator, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(
  body: BitArray,
) -> Result(ChatChannelModeratorRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(channel_type, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(channel_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(character_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(moderator, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChatChannelModeratorRequest(
    channel_type:,
    channel_id:,
    character_name:,
    moderator:,
  ))
}
