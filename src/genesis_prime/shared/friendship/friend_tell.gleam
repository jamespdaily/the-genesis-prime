//// What one game connection tells another about a friend invite or a home, with no answer
//// awaited (genesis_prime/platform/step/step `Tell`): the invite to the player named, the three
//// replies it gets, the tells of the neighbour links, a home's change of who may enter and a change
//// of an account's friends. The
//// invite is held by the invited player's connection, so the two connections never wait on each
//// other. The connection rule (genesis_prime/connection/connection)
//// sends and takes them; the invite rule (genesis_prime/character/friendship/friend_invite) decides
//// what each does.
////
//// ```
//// sender conn ── Invite ──────────────▶ the invitee's conn (CharacterNamed, through a watch)
//// invitee conn ── Held | Refused | Accepted ──▶ the sender's conn (Connection)
//// ```

import genesis_prime/platform/step/step.{type ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/shared/friendship/neighbour_tell

/// Who sends an invite, as the invitee's 0x03BA shows the sender and as the store fences the
/// accept: the character's identity in the realm, its name, class, path and level, and the
/// account and login epoch that own it.
pub type Sender {
  Sender(
    realm_id: Int,
    character_id: Int,
    name: String,
    class_id: Int,
    path_id: Int,
    level: Int,
    account_id: store.AccountId,
    epoch: store.SessionEpoch,
  )
}

/// A tell about an invite. A reply names the invite it answers by the sender's own number of
/// it (`watch`), the sender's character (`inviter`) and the invited character (`invitee`): the
/// sender takes a reply only for an invite it holds, so a late reply after it camped and
/// entered another character is dropped.
pub type Tell {
  /// An invite for the character `invitee`, to the connection whose player is named: `from` is
  /// the sender's connection, which the replies go to, and `note` the text the sender typed.
  Invite(
    from: ConnectionId,
    watch: Int,
    invitee: Int,
    sender: Sender,
    note: String,
  )
  /// The invitee's connection holds the invite and showed it to its player.
  Held(watch: Int, inviter: Int, invitee: Int)
  /// The invite ends with this result of the client's table
  /// (`lua.FriendshipLib.FriendshipResult`): the invitee declined it, or it timed out, or
  /// the invitee could not hold it.
  Refused(watch: Int, inviter: Int, invitee: Int, result: Int)
  /// The invitee accepted and the store holds both entries: `entry` is the sender's own.
  Accepted(watch: Int, inviter: Int, invitee: Int, entry: store.HeldFriendship)
  /// A tell of the neighbour links (genesis_prime/shared/friendship/neighbour_tell), which the
  /// friend invites pass on.
  Neighbour(tell: neighbour_tell.Tell)
  /// Who may enter the home `residence_id` may have changed, told by its owner's connection to
  /// those of the players who visit it (`step.HomeVisitors`).
  HomeChanged(residence_id: Int)
  /// The account's friends or invites may have changed, told to each character of the account by
  /// the process that wrote the change: it names nothing, so the receiver reads its list again.
  AccountFriendsChanged
}
