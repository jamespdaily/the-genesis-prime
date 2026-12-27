//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `friend_window`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/account_set_auto_replies.{
  type AccountSetAutoReplies,
}
import genesis_prime/data/message/account_set_display_name.{
  type AccountSetDisplayName,
}
import genesis_prime/data/message/account_set_ignore_strangers.{
  type AccountSetIgnoreStrangers,
}
import genesis_prime/data/message/account_set_presence.{type AccountSetPresence}
import genesis_prime/data/message/account_set_public_note.{
  type AccountSetPublicNote,
}
import genesis_prime/data/message/friendship_locations_request.{
  type FriendshipLocationsRequest,
}
import genesis_prime/data/message/friendship_set_lock.{type FriendshipSetLock}
import genesis_prime/data/message/friendship_set_note_by_name.{
  type FriendshipSetNoteByName,
}

/// A message the feature takes, with what it says.
pub type FriendWindowAsked {
  /// 0x03BF: the client asks for the zones of friends: the identities of the
  /// character friends, then the account friendship ids of the account friends;
  /// the friends window sends it for the listed friends it shows online.
  FriendshipLocationsRequest(message: FriendshipLocationsRequest)
  /// 0x03C8: the client sets the note of a friend it names, which /friendNote
  /// sends; the client has checked the note against text rule 12 before it
  /// sends, and raises result 10 itself when it fails.
  FriendshipSetNoteByName(message: FriendshipSetNoteByName)
  /// 0x00B8: the client's 'Allow friend requests' switch: 1 to block them.
  FriendshipSetLock(message: FriendshipSetLock)
  /// 0x039B: the client sets the player's account display name, after it has
  /// checked it against text rule 18.
  AccountSetDisplayName(message: AccountSetDisplayName)
  /// 0x039E: the client ignores or takes account friend requests of strangers.
  AccountSetIgnoreStrangers(message: AccountSetIgnoreStrangers)
  /// 0x03A7: the client sets the player's presence state, at most once in 800
  /// ms.
  AccountSetPresence(message: AccountSetPresence)
  /// 0x03AC: the client sets the player's public note, after it has checked it
  /// against text rule 20.
  AccountSetPublicNote(message: AccountSetPublicNote)
  /// 0x03B7: the client sets the two automatic replies, each after text rule 7:
  /// the away text and the busy text.
  AccountSetAutoReplies(message: AccountSetAutoReplies)
}
