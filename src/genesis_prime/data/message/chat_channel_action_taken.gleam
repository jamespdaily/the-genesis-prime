//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x01B5 (chat_channel_action_taken), server to client: a moderation
//// action on a chat channel the client holds, which it prints: the channel,
//// the actor's name, the name acted on and the action. Its fields are listed
//// in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x1b5` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/chat_channel_action.{type ChatChannelAction}
import gleam/result

/// The message's number.
pub const message_id = 0x01B5

/// The body of message 0x01B5, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type ChatChannelActionTaken {
  ChatChannelActionTaken(
    channel_type: Int,
    channel_id: Int,
    actor_name: String,
    acted_on_name: String,
    action: ChatChannelAction,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: ChatChannelActionTaken,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("channel_type", message.channel_type, 14)
  |> bit_stream.write_unsigned("channel_id", message.channel_id, 64)
  |> bit_stream.write_wide_text("actor_name", message.actor_name)
  |> bit_stream.write_wide_text("acted_on_name", message.acted_on_name)
  |> bit_stream.write_unsigned(
    "action",
    chat_channel_action.to_value(message.action),
    4,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(ChatChannelActionTaken, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(channel_type, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(channel_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(actor_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(acted_on_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(action, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  let action = chat_channel_action.from_value(action)
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(ChatChannelActionTaken(
    channel_type:,
    channel_id:,
    actor_name:,
    acted_on_name:,
    action:,
  ))
}
