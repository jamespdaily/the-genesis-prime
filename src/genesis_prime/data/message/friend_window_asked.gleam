//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `friend_window`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/friendship_locations_request.{
  type FriendshipLocationsRequest,
}
import genesis_prime/data/message/friendship_set_note_by_name.{
  type FriendshipSetNoteByName,
}

/// A message the feature takes, with what it says.
pub type FriendWindowAsked {
  /// 0x03BF: the client asks for the zones of friends: the identities of
  /// account friends' characters, then the friendship ids of the character
  /// friends; the friends window sends it for the listed friends it shows
  /// online.
  FriendshipLocationsRequest(message: FriendshipLocationsRequest)
  /// 0x03C8: the client sets the note of a friend it names, which /friendNote
  /// sends; the client has checked the note against text rule 12 before it
  /// sends, and raises result 10 itself when it fails.
  FriendshipSetNoteByName(message: FriendshipSetNoteByName)
}
