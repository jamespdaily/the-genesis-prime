//// The ignore and rival actions of a scripted client: each encodes its message with the codec,
//// sends it as a world message, reads what the server wrote in answer and gives that decoded.

import bots/game_client.{type Game}
import genesis_prime/data/message/friendship_entry.{type FriendshipEntry}
import genesis_prime/data/message/friendship_result.{type FriendshipResult}
import genesis_prime/platform/socket/frame.{type Frame}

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

/// The answer the frames make.
pub fn answer_in(frames _frames: List(Frame)) -> Answer {
  panic as "friend_bot.answer_in is not built"
}

/// The entries of the one 0x3BE among the frames, as the entry burst of a login holds it.
pub fn listing_in(frames _frames: List(Frame)) -> List(FriendshipEntry) {
  panic as "friend_bot.listing_in is not built"
}

/// Sends the add of `name` in the realm named `realm_name`, of the type `friendship_type`, with
/// `note`, and reads nothing.
pub fn send_add(
  game _game: Game,
  name _name: String,
  realm_name _realm_name: String,
  friendship_type _friendship_type: Int,
  note _note: String,
) -> Nil {
  panic as "friend_bot.send_add is not built"
}

/// The add of `name`: what the server wrote up to its pong, and the bytes beyond it.
pub fn add(
  game _game: Game,
  have _have: BitArray,
  name _name: String,
  realm_name _realm_name: String,
  friendship_type _friendship_type: Int,
  note _note: String,
) -> #(Answer, BitArray) {
  panic as "friend_bot.add is not built"
}

/// Sends the removal of the entry of the type `friendship_type` about the character
/// `character_id` of the realm `realm_id`, and reads nothing.
pub fn send_remove_by_identity(
  game _game: Game,
  realm_id _realm_id: Int,
  character_id _character_id: Int,
  friendship_type _friendship_type: Int,
) -> Nil {
  panic as "friend_bot.send_remove_by_identity is not built"
}

/// The removal by identity: what the server wrote up to its pong, and the bytes beyond it.
pub fn remove_by_identity(
  game _game: Game,
  have _have: BitArray,
  realm_id _realm_id: Int,
  character_id _character_id: Int,
  friendship_type _friendship_type: Int,
) -> #(Answer, BitArray) {
  panic as "friend_bot.remove_by_identity is not built"
}

/// Sends the removal of the entry of the type `friendship_type` about the character `name` of
/// the realm named `realm_name`, and reads nothing.
pub fn send_remove_by_name(
  game _game: Game,
  name _name: String,
  realm_name _realm_name: String,
  friendship_type _friendship_type: Int,
) -> Nil {
  panic as "friend_bot.send_remove_by_name is not built"
}

/// The removal by name: what the server wrote up to its pong, and the bytes beyond it.
pub fn remove_by_name(
  game _game: Game,
  have _have: BitArray,
  name _name: String,
  realm_name _realm_name: String,
  friendship_type _friendship_type: Int,
) -> #(Answer, BitArray) {
  panic as "friend_bot.remove_by_name is not built"
}

/// What the server wrote up to its pong, decoded, for a client that sent its actions with the
/// `send_` functions.
pub fn read_answer(
  game _game: Game,
  have _have: BitArray,
) -> #(Answer, BitArray) {
  panic as "friend_bot.read_answer is not built"
}
