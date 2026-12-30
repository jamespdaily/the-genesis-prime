//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `friend_window`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/account_friend_invite_answer.{
  type AccountFriendInviteAnswer,
}
import genesis_prime/data/message/account_friend_invite_by_email.{
  type AccountFriendInviteByEmail,
}
import genesis_prime/data/message/account_friend_invite_by_friend.{
  type AccountFriendInviteByFriend,
}
import genesis_prime/data/message/account_friend_invite_seen.{
  type AccountFriendInviteSeen,
}
import genesis_prime/data/message/account_friend_private_note_set.{
  type AccountFriendPrivateNoteSet,
}
import genesis_prime/data/message/account_friend_remove.{
  type AccountFriendRemove,
}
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
import genesis_prime/data/message/duel_ignore_requests.{type DuelIgnoreRequests}
import genesis_prime/data/message/friendship_locations_request.{
  type FriendshipLocationsRequest,
}
import genesis_prime/data/message/friendship_set_lock.{type FriendshipSetLock}
import genesis_prime/data/message/friendship_set_note_by_name.{
  type FriendshipSetNoteByName,
}
import genesis_prime/data/message/holomark_visibility.{type HolomarkVisibility}
import genesis_prime/data/message/neighbour_evict_request.{
  type NeighbourEvictRequest,
}
import genesis_prime/data/message/neighbour_invite_answer.{
  type NeighbourInviteAnswer,
}
import genesis_prime/data/message/neighbour_invite_request.{
  type NeighbourInviteRequest,
}
import genesis_prime/data/message/neighbour_level_request.{
  type NeighbourLevelRequest,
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
  /// 0x0397: the client invites the account registered to this email to be an
  /// account friend, after it has checked the email against text rule 21 and
  /// the note against text rule 22.
  AccountFriendInviteByEmail(message: AccountFriendInviteByEmail)
  /// 0x0398: the client invites a character friend it holds to be an account
  /// friend (AccountAddByUpgrade), after it has checked the note against text
  /// rule 22.
  AccountFriendInviteByFriend(message: AccountFriendInviteByFriend)
  /// 0x03A1: the client answers an account friend invite by its id: the bit is
  /// 1 to accept.
  AccountFriendInviteAnswer(message: AccountFriendInviteAnswer)
  /// 0x03A2: the player has seen an account friend invite; the client marks it
  /// itself and sends it once.
  AccountFriendInviteSeen(message: AccountFriendInviteSeen)
  /// 0x03AF: the client removes an account friend by its friendship id.
  AccountFriendRemove(message: AccountFriendRemove)
  /// 0x039D: the client sets the private note on an account friend, after it
  /// has checked the note against text rule 19.
  AccountFriendPrivateNoteSet(message: AccountFriendPrivateNoteSet)
  /// 0x0512: the client invites a character to be the player's neighbour, named
  /// by an identity or by a name; a sender fills one of the two.
  NeighbourInviteRequest(message: NeighbourInviteRequest)
  /// 0x0513: the client's answer to the neighbour invite it holds: 1 to accept,
  /// 0 to decline; it names no inviter.
  NeighbourInviteAnswer(message: NeighbourInviteAnswer)
  /// 0x0515: the client evicts a neighbour, named by an identity or by a name.
  NeighbourEvictRequest(message: NeighbourEvictRequest)
  /// 0x0518: the client sets the level of a neighbour, named by an identity or
  /// by a name; the typed command sends any number.
  NeighbourLevelRequest(message: NeighbourLevelRequest)
  /// 0x0170: the client's 'ignore duel requests' switch: 1 to be asked to no
  /// duel.
  DuelIgnoreRequests(message: DuelIgnoreRequests)
  /// 0x010C: the client says which parts of the guild holomark the player
  /// shows: the left, the right and the back one hidden, and the near distance.
  HolomarkVisibility(message: HolomarkVisibility)
}
