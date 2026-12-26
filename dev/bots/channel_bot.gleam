//// The custom chat channel actions of a scripted client (join by name, which makes the channel
//// when there is none, leave, ask for the members) and the reading of its joins: each action
//// encodes its message with the codec and sends it as a world message, and reads nothing.

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/chat_channel_join_request.{
  ChatChannelJoinRequest,
}
import genesis_prime/data/message/chat_channel_joined.{type ChatChannelJoined}
import genesis_prime/data/message/chat_channel_leave_request.{
  ChatChannelLeaveRequest,
}
import genesis_prime/data/message/chat_channel_list_request.{
  ChatChannelListRequest,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/chat/chat_channel
import gleam/list

/// The wire type of a custom channel.
fn custom() -> Int {
  chat_channel.id(chat_channel.Custom)
}

/// Joins the channel `name` with `password` (none is empty), as the client's join does, with
/// the client's number of the command.
pub fn join(
  game game: Game,
  name name: String,
  password password: String,
  command_number command_number: Int,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: chat_channel_join_request.message_id,
    encoded: chat_channel_join_request.encode(ChatChannelJoinRequest(
      channel_type: custom(),
      name:,
      password:,
      command_number:,
    )),
  )
}

/// Leaves the custom channel.
pub fn leave(game game: Game, channel_id channel_id: Int) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: chat_channel_leave_request.message_id,
    encoded: chat_channel_leave_request.encode(ChatChannelLeaveRequest(
      channel_type: custom(),
      channel_id:,
    )),
  )
}

/// Asks for the custom channel's members.
pub fn list_members(game game: Game, channel_id channel_id: Int) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: chat_channel_list_request.message_id,
    encoded: chat_channel_list_request.encode(ChatChannelListRequest(
      channel_type: custom(),
      channel_id:,
    )),
  )
}

/// The joins of custom channels among the frames.
pub fn joined_in(frames frames: List(Frame)) -> List(ChatChannelJoined) {
  bot_frames.decoded(
    frames,
    chat_channel_joined.message_id,
    chat_channel_joined.decode,
  )
  |> list.filter(fn(joined) { joined.channel_type == custom() })
}
