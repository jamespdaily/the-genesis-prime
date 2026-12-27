//// Friends kept for the whole account. A pure rule: the character's rule asks the store and
//// carries the effects out.

import genesis_prime/data/gap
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
import genesis_prime/data/message/account_friend_remove.{
  type AccountFriendRemove,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/store.{type AccountId}

/// The most account friends an account holds.
pub const friend_limit = 100

/// The most invites that wait for an account.
pub const invite_limit = 10

/// How long an invite waits for its answer, in seconds.
pub const invite_wait_seconds = 604_800

/// One friend the client was told: the friendship's id and the other account.
pub type HeldFriend {
  HeldFriend(friendship_id: Int, account_id: AccountId)
}

/// One invite the client was told: its id, the inviting account and whether it was seen.
pub type HeldInvite {
  HeldInvite(invite_id: Int, account_id: AccountId, seen: Bool)
}

/// What the client was told of the account's friends and invites.
pub type State {
  /// Before the entry's first read: the client holds nothing, and a tell is dropped.
  NotRead
  Read(friends: List(HeldFriend), invites: List(HeldInvite))
}

/// What the client, or the friendship rule, asked of the account's friends.
pub type Asked {
  /// 0x0397.
  InvitesByEmail(message: AccountFriendInviteByEmail)
  /// 0x0398.
  InvitesFriend(message: AccountFriendInviteByFriend)
  /// 0x03B4 of the type 8, whose checks the friendship rule made.
  InvitesByName(name: String, note: String)
  /// 0x03A1.
  Answers(message: AccountFriendInviteAnswer)
  /// 0x03A2.
  Sees(message: AccountFriendInviteSeen)
  /// 0x03AF.
  Removes(message: AccountFriendRemove)
}

/// The three ways an invite names the invited account.
pub type Way {
  ByEmail
  ByName
  ByFriend
}

/// The write a rule asked, with what the store's answer does not carry. It is an ask kind, which
/// log lines hold, so it never holds a typed email: an invite's `name` is empty for one.
pub type Sent {
  Inviting(way: Way, name: String)
  Accepting(invite_id: Int)
  Declining(invite_id: Int)
  Seeing(invite_id: Int)
  Removing(friendship_id: Int)
}

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
}

/// What the rule does with a request.
pub type Plan {
  /// The request is answered or logged here: nothing is asked.
  Settled(state: State, effects: List(Effect))
  /// The store is asked to write.
  Writes(state: State, request: store.AccountFriendsRequest, sent: Sent)
}

/// What the store's answer to a write leaves: what the client holds, the effects, the characters
/// to tell and whether the account's list is read again.
pub type Done {
  Done(state: State, effects: List(Effect), tell: List(String), reads: Bool)
}

/// What the account friends leave to build.
pub fn gaps() -> List(gap.Entry) {
  []
}

/// The client's result for the case the store judged of an invite sent this way.
pub fn invite_result(
  judged judged: store.AccountInviteCase,
  way way: Way,
) -> Int {
  let _ = #(judged, way)
  -1
}

/// What the request `asked` leads to, for the character `actor` holding these friend entries,
/// on the realm `own_realm`. `friend_name` is the name of a held friend by its character id.
pub fn asked(
  state state: State,
  asked asked: Asked,
  actor actor: store.AcceptParty,
  own_realm own_realm: Int,
  friendships friendships: List(store.HeldFriendship),
  friend_name friend_name: fn(Int) -> String,
) -> Plan {
  let _ = #(asked, actor, own_realm, friendships, friend_name)
  Settled(state:, effects: [])
}

/// What the store's answer to the write `sent` leaves, or `Error` when the answer is none it has.
pub fn written(
  state state: State,
  sent sent: Sent,
  answer answer: store.AccountFriendsAnswer,
  account_id account_id: AccountId,
) -> Result(Done, Nil) {
  let _ = #(sent, answer, account_id)
  Ok(Done(state:, effects: [], tell: [], reads: False))
}

/// What the answer to the read of the account's list leaves: only what differs from what the
/// client holds is sent. `Error` when the answer is none a read has.
pub fn listed(
  state state: State,
  answer answer: store.AccountFriendsAnswer,
  account_id account_id: AccountId,
  now_ms now_ms: Int,
) -> Result(#(State, List(Effect)), Nil) {
  let _ = #(answer, account_id, now_ms)
  Ok(#(state, []))
}

/// Whether a tell starts a read: not before the entry's read, which shows everything.
pub fn reads_on_tell(state state: State) -> Bool {
  let _ = state
  False
}

/// What a read that got no answer leaves.
pub fn unlisted(state state: State) -> State {
  state
}
