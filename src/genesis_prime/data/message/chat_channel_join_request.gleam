//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01BA (chat_channel_join_request), client to server: the client
//// asks to join a chat channel by name, with a password (empty for none) and
//// the command number the player asks for (0 for none). Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x1ba` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x01BA

/// The body of message 0x01BA, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChatChannelJoinRequest {
  ChatChannelJoinRequest(
    channel_type: Int,
    name: String,
    password: String,
    command_number: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: ChatChannelJoinRequest,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("channel_type", message.channel_type, 13)
  |> bit_stream.write_wide_text("name", message.name)
  |> bit_stream.write_wide_text("password", message.password)
  |> bit_stream.write_unsigned("command_number", message.command_number, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChatChannelJoinRequest, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(channel_type, reader) <- result.try(bit_stream.read_unsigned(reader, 13))
  use #(name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(password, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(command_number, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChatChannelJoinRequest(channel_type:, name:, password:, command_number:))
}
