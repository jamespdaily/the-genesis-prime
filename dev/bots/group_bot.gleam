//// The group actions of a scripted client (invite, accept an invite, leave or disband, ask to
//// join, answer a request): each encodes its message with the codec and sends it as a world
//// message. A group frame comes from another process than the connection's pong, so a caller
//// waits for the message it expects with `await`.

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/group_invite.{GroupInvite}
import genesis_prime/data/message/group_invite_response.{GroupInviteResponse}
import genesis_prime/data/message/group_leave.{GroupLeave}
import genesis_prime/data/message/group_request_answer.{GroupRequestAnswer}
import genesis_prime/data/message/group_request_join.{GroupRequestJoin}
import gleam/list

/// The invite of `name` in the realm named `realm_name`, the player's own for an empty one.
pub fn invite(
  game game: Game,
  name name: String,
  realm_name realm_name: String,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: group_invite.message_id,
    encoded: group_invite.encode(GroupInvite(name:, realm_name:)),
  )
}

/// The accept of the invite `invite_id`.
pub fn accept(game game: Game, invite_id invite_id: Int) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: group_invite_response.message_id,
    encoded: group_invite_response.encode(GroupInviteResponse(
      invite_id:,
      accepted: 1,
      roles: 0,
    )),
  )
}

/// Leaves the group `group_id`, or disbands it with `disband` 1.
pub fn leave(
  game game: Game,
  group_id group_id: Int,
  disband disband: Int,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: group_leave.message_id,
    encoded: group_leave.encode(GroupLeave(group_id:, disband:)),
  )
}

/// Asks to join the group of `name`.
pub fn ask_to_join(game game: Game, name name: String) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: group_request_join.message_id,
    encoded: group_request_join.encode(GroupRequestJoin(name:, realm_name: "")),
  )
}

/// Accepts the request to join `token`, of the requester `name`.
pub fn accept_request(
  game game: Game,
  token token: Int,
  name name: String,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: group_request_answer.message_id,
    encoded: group_request_answer.encode(GroupRequestAnswer(
      request_token: token,
      accepted: 1,
      requester_name: name,
      answers_request: 1,
    )),
  )
}

/// Reads until the server writes the message `message_id`, and gives the first such message
/// decoded, with the bytes kept beyond what was read.
pub fn await(
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
  decode decode: fn(BitArray) -> Result(a, error),
) -> #(a, BitArray) {
  let #(frames, have) =
    game_client.read_until(game:, have:, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == message_id })
    })
  case bot_frames.decoded(frames, message_id, decode) {
    [first, ..] -> #(first, have)
    [] -> panic as "the message the server wrote does not decode"
  }
}
