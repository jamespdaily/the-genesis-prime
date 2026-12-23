//// What one game connection tells another before an invite or a join request reaches the
//// groups service (genesis_prime/platform/groups/groups_rule), with no answer awaited
//// (genesis_prime/platform/step/step `Tell`): the told player's connection is the one that holds
//// its ignore list.
////
//// ```
//// sender conn ── Invite | JoinRequest ──▶ the named player's conn (CharacterNamed, through a watch)
////      that conn ── Offer | Request ──▶ groups          the sender is not ignored
////      that conn ── NotDelivered ──▶ the sender's conn   the sender is ignored
//// ```
////
//// A watch that ends shows the sender that no player holds the name.

import genesis_prime/platform/groups/groups_rule.{type Card, type Identity}
import genesis_prime/platform/step/step.{type ConnectionId}

/// A tell between connections about a group. `watch` is the sender's own number of what it
/// sent, and `from` the sender's connection, which `NotDelivered` goes to. `invitee` and
/// `member` are the folded name (`character_name.fold`) of the character the tell is for: the
/// told connection drops one for a character it no longer plays.
pub type Tell {
  /// The inviter's card, to the invitee.
  Invite(from: ConnectionId, watch: Int, invitee: String, inviter: Card)
  /// The requester's card, to a member of the group it asks to join.
  JoinRequest(from: ConnectionId, watch: Int, member: String, requester: Card)
  /// The told player ignores the sender. `sender` is the character the tell came from, so a
  /// reply after it camped and entered another is dropped.
  NotDelivered(watch: Int, sender: Identity)
}
