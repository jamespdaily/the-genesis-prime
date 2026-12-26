//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01CE (chat_channel_mute_request), client to server: the client
//// asks to mute (1) or unmute (0) a member of a chat channel it holds; the
//// name is empty when /chmutechannel asks (0x1404072b0). Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x1ce` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x01CE

/// The body of message 0x01CE, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChatChannelMuteRequest {
  ChatChannelMuteRequest(
    channel_type: Int,
    channel_id: Int,
    character_name: String,
    muted: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: ChatChannelMuteRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("channel_type", message.channel_type, 14)
  |> bit_stream.write_unsigned("channel_id", message.channel_id, 64)
  |> bit_stream.write_wide_text("character_name", message.character_name)
  |> bit_stream.write_unsigned("muted", message.muted, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChatChannelMuteRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(channel_type, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(channel_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(character_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(muted, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChatChannelMuteRequest(channel_type:, channel_id:, character_name:, muted:))
}
