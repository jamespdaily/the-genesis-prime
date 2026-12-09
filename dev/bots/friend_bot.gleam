//// The ignore and rival actions of a scripted client: each encodes its message with the codec,
//// sends it as a world message, reads what the server wrote in answer and gives that decoded.
//// The answer to every action is all the server wrote up to its pong, which is all it wrote
//// before it took the ping (`game_client.read_until_pong`).

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/friendship_add_request.{FriendshipAddRequest}
import genesis_prime/data/message/friendship_added
import genesis_prime/data/message/friendship_entry.{type FriendshipEntry}
import genesis_prime/data/message/friendship_list
import genesis_prime/data/message/friendship_remove_by_identity.{
  FriendshipRemoveByIdentity,
}
import genesis_prime/data/message/friendship_remove_by_name.{
  FriendshipRemoveByName,
}
import genesis_prime/data/message/friendship_removed
import genesis_prime/data/message/friendship_result.{type FriendshipResult}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/result
import gleam/string

/// What the server wrote in answer to an action, each message kind decoded in the order it came,
/// and every frame as it came.
pub type Answer {
  Answer(
    frames: List(Frame),
    /// 0x3B5: an entry the client's list now holds.
    added: List(FriendshipEntry),
    /// 0x3C3: the friendship id of an entry that is gone.
    removed: List(Int),
    /// 0x3C4: a refusal, with the name and the result number.
    results: List(FriendshipResult),
  )
}

/// The answer the frames make, each message decoded as the client's reader reads it.
pub fn answer_in(frames frames: List(Frame)) -> Answer {
  Answer(
    frames:,
    added: bot_frames.decoded(frames, friendship_added.message_id, fn(body) {
      friendship_added.decode(body)
      |> result.map(fn(message) { message.entry })
    }),
    removed: bot_frames.decoded(frames, friendship_removed.message_id, fn(body) {
      friendship_removed.decode(body)
      |> result.map(fn(message) { message.friendship_id })
    }),
    results: bot_frames.decoded(
      frames,
      friendship_result.message_id,
      friendship_result.decode,
    ),
  )
}

/// The entries of the one 0x3BE among the frames, as the entry burst of a login holds it.
pub fn listing_in(frames frames: List(Frame)) -> List(FriendshipEntry) {
  case
    bot_frames.decoded(
      frames,
      friendship_list.message_id,
      friendship_list.decode,
    )
  {
    [listing] -> listing.entries
    _ -> panic as "the entry burst of a login holds one 0x3BE"
  }
}

/// The add of `name` in the realm named `realm_name`, of the type `friendship_type`, with `note`,
/// as a world message's number and body, for a client that sends many in one write
/// (`game_client.send_worlds`).
pub fn add_message(
  name name: String,
  realm_name realm_name: String,
  friendship_type friendship_type: Int,
  note note: String,
) -> #(Int, BitArray) {
  #(
    friendship_add_request.message_id,
    body_of(
      friendship_add_request.encode(FriendshipAddRequest(
        target_name: name,
        realm_name:,
        friendship_type:,
        note:,
      )),
    ),
  )
}

/// Sends the add of `name` in the realm named `realm_name`, of the type `friendship_type`, with
/// `note`, and reads nothing, for a client that goes on reading its socket while the server
/// answers.
pub fn send_add(
  game game: Game,
  name name: String,
  realm_name realm_name: String,
  friendship_type friendship_type: Int,
  note note: String,
) -> Nil {
  let #(message_id, body) =
    add_message(name:, realm_name:, friendship_type:, note:)
  game_client.send_world(game:, message_id:, body:)
}

/// The add of `name`: what the server wrote up to its pong, and the bytes beyond it.
pub fn add(
  game game: Game,
  have have: BitArray,
  name name: String,
  realm_name realm_name: String,
  friendship_type friendship_type: Int,
  note note: String,
) -> #(Answer, BitArray) {
  send_add(game:, name:, realm_name:, friendship_type:, note:)
  read_answer(game:, have:)
}

/// The removal of the entry of the type `friendship_type` about the character `character_id` of
/// the realm `realm_id`: what the server wrote up to its pong, and the bytes beyond it.
pub fn remove_by_identity(
  game game: Game,
  have have: BitArray,
  realm_id realm_id: Int,
  character_id character_id: Int,
  friendship_type friendship_type: Int,
) -> #(Answer, BitArray) {
  sent(
    game:,
    message_id: friendship_remove_by_identity.message_id,
    encoded: friendship_remove_by_identity.encode(FriendshipRemoveByIdentity(
      realm_id:,
      character_id:,
      friendship_type:,
    )),
  )
  read_answer(game:, have:)
}

/// The removal of the entry of the type `friendship_type` about the character `name` of the realm
/// named `realm_name`, as a world message's number and body, for a client that reads its socket
/// by its own rule (`game_client.send_world`).
pub fn remove_by_name_message(
  name name: String,
  realm_name realm_name: String,
  friendship_type friendship_type: Int,
) -> #(Int, BitArray) {
  #(
    friendship_remove_by_name.message_id,
    body_of(
      friendship_remove_by_name.encode(FriendshipRemoveByName(
        name:,
        realm_name:,
        friendship_type:,
      )),
    ),
  )
}

/// The removal of the entry of the type `friendship_type` about the character `name` of the realm
/// named `realm_name`: what the server wrote up to its pong, and the bytes beyond it.
pub fn remove_by_name(
  game game: Game,
  have have: BitArray,
  name name: String,
  realm_name realm_name: String,
  friendship_type friendship_type: Int,
) -> #(Answer, BitArray) {
  let #(message_id, body) =
    remove_by_name_message(name:, realm_name:, friendship_type:)
  game_client.send_world(game:, message_id:, body:)
  read_answer(game:, have:)
}

/// What the server wrote up to its pong, decoded, for a client that sent its adds with
/// `send_add`.
pub fn read_answer(
  game game: Game,
  have have: BitArray,
) -> #(Answer, BitArray) {
  let #(frames, have) = game_client.read_until_pong(game:, have:, number: 1)
  #(answer_in(frames:), have)
}

/// Sends the encoded message as a world message.
fn sent(
  game game: Game,
  message_id message_id: Int,
  encoded encoded: Result(BitArray, error),
) -> Nil {
  game_client.send_world(game:, message_id:, body: body_of(encoded))
}

/// The bytes of an encoded message. An encode that fails is the bot's own fault, which stops it.
fn body_of(encoded: Result(BitArray, error)) -> BitArray {
  case encoded {
    Ok(body) -> body
    Error(error) ->
      panic as { "a friendship message encodes: " <> string.inspect(error) }
  }
}
