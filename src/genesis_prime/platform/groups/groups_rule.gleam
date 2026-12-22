//// The groups service's rule: every group on the server, held in memory, and the invites and
//// join requests waiting. A group is one of at most 5 players (`GroupDisplay.sizes`). The one
//// process takes tells only and asks no process; each connection's group feature watches it
//// (`step.Groups`), tells it a `Message` and turns each `Delivery` into the client's frames.
////
//// ```
//// invite:  inviter conn ── group_tell.Invite ──▶ invitee conn ── Offer ──▶ groups
////          groups ── Invited ──▶ invitee; InviteResult(Sent) ──▶ inviter
////          (the invitee ignores the inviter: NotDelivered ──▶ inviter, nothing reaches groups)
//// accept:  Answer ──▶ groups ── Joined ──▶ the joiner, and the inviter if it had no group
////                            ── Added ──▶ other members; InviteResult(Accepted) ──▶ inviter
//// expiry:  timer ──▶ InviteResult(ExpiredInviter) ──▶ inviter; (ExpiredInvitee) ──▶ invitee
//// join:    Request ──▶ groups ── JoinRequested ──▶ leader; leader's Reply ──▶ groups
//// leave:   Leave ──▶ Left(Left) ──▶ leaver; Removed ──▶ the others
//// disband: Disband ──▶ Left(Disband) ──▶ every member
//// camp:    Absent ──▶ FlagsChanged(disconnected) ──▶ others; Present ──▶ Joined ──▶ it
//// a member's connection ends `Crashed` ──▶ FlagsChanged(disconnected) ──▶ others
//// ```
////
//// What fails, and what a client sees:
//// - **The service restarts**, every group lost: each member's connection sends itself out with
////   reason RemovedByServer, closes an open invite with ExpiredInvitee and tells `Present`
////   again. A watch that ends `Stopped` (the server stopping) sends nothing.
//// - **The service is not running** (its supervisor gave up): the connection answers an invite
////   or a join request with Busy, a guess; no connection ends.
//// - **A member's connection ends** `Crashed` (a crash or a logout): the member keeps its place
////   and gets the disconnected flag. `Stopped`: nothing is sent.
//// - **An invite expires while its answer is on the way:** the mailbox's order decides.
//// - **A second invite** to the same character: Pending from the same inviter, IsInvited from
////   another. **The inviter leaves** with one pending: it ends with ExpiredInvitee.
//// - **An answer to no invite** is logged and ignored.

import genesis_prime/data/message/group_action_result.{type GroupActionResult}
import genesis_prime/data/message/group_character.{type GroupCharacter}
import genesis_prime/data/message/group_remove_reason.{type GroupRemoveReason}
import genesis_prime/data/message/group_result.{type GroupResult}
import genesis_prime/platform/step/step.{
  type ConnectionId, type QuietServiceInput, type QuietServiceStep, type WatchId,
  Effects, Rule, Stop, Stopping,
}
import gleam/dict.{type Dict}

/// The service's name in its rule and its log lines.
const rule_name = "groups"

/// A character, as the client's group messages name one.
pub type Identity {
  Identity(realm_id: Int, character_id: Int)
}

/// A player as the others see it in a group: its identity and the member record's details
/// (0x140082420), which its own connection reads as it sends the card.
pub type Card {
  Card(identity: Identity, details: GroupCharacter)
}

/// A member's whole flags word; the client names its bits by the table at 0x140c39100.
pub type Flags =
  Int

/// bCanInvite: the member may invite.
pub const can_invite: Flags = 2

/// bCanKick: the member may kick.
pub const can_kick: Flags = 4

/// bDisconnected: the member has no character in the world.
pub const disconnected: Flags = 8

/// One invite, numbered by the service; 0x41f carries it and 0x41a answers it.
pub type InviteId {
  InviteId(Int)
}

/// One join request, numbered by the service; 0x424 carries it and 0x453 answers it.
pub type Token {
  Token(Int)
}

/// One group, numbered by the service.
pub type GroupId {
  GroupId(Int)
}

/// A member of a group.
pub type Member {
  Member(card: Card, flags: Flags)
}

/// A group as its members are told of it: `members` in the order they joined, the order the
/// client's member index counts.
pub type Roster {
  Roster(group: GroupId, leader: Identity, max_size: Int, members: List(Member))
}

/// How long an invite or a join request waits, a guess the server makes (the client's 30 s
/// countdown is for display only), and the most members a group holds (`GroupDisplay.sizes`).
pub type Settings {
  Settings(invite_ms: Int, max_size: Int)
}

/// What a connection tells the service. `from` is the teller's own character, which the
/// connection fills in: a tell carries no sender.
pub type Message {
  /// The character entered the world from character select, on this connection.
  Present(identity: Identity, connection: ConnectionId)
  /// The character left the world for character select.
  Absent(identity: Identity)
  /// An invite that passed the invitee's ignore check; `to` is the invitee's own card.
  Offer(from: Card, to: Card)
  /// A join request that passed the ignore check of the member it names.
  Request(requester: Card, member: Identity)
  /// The invitee's 0x41a; `card` is its own, fresh.
  Answer(invite: InviteId, accept: Bool, card: Card)
  /// The leader's 0x453.
  Reply(from: Identity, token: Token, accept: Bool)
  /// 0x42b with its bit 0.
  Leave(from: Identity, group: GroupId)
  /// 0x42b with its bit 1.
  Disband(from: Identity, group: GroupId)
  /// 0x428.
  Kick(from: Identity, group: GroupId, member: Identity)
  /// 0x446.
  Promote(from: Identity, group: GroupId, member: Identity)
}

/// What the service sends a connection, one for each frame its group feature writes.
pub type Delivery {
  /// 0x41f: the invite and the members the invitee is shown.
  Invited(
    invite: InviteId,
    leader_index: Int,
    inviter_index: Int,
    members: List(Card),
  )
  /// 0x41d: how an invite fares; `name` is the other player's.
  InviteResult(name: String, result: GroupResult)
  /// 0x424, to the leader.
  JoinRequested(token: Token, requester: Card)
  /// 0x456 for a join request; `name` is the other player's.
  RequestResult(name: String, result: GroupResult)
  /// 0x427: the group, and which of its members the receiver is.
  Joined(own: Identity, roster: Roster)
  /// 0x405.
  Added(group: GroupId, member: Member)
  /// 0x450: another member is out.
  Removed(group: GroupId, member: Identity, reason: GroupRemoveReason)
  /// 0x42d: the receiver is out.
  Left(group: GroupId, reason: GroupRemoveReason)
  /// 0x447.
  Promoted(group: GroupId, leader: Identity)
  /// 0x443: a request of the receiver's that was refused.
  ActionResult(group: GroupId, member: Identity, result: GroupActionResult)
  /// 0x437: a member's whole flags word; `from_promotion` is its trailing bit.
  FlagsChanged(
    group: GroupId,
    member: Identity,
    member_index: Int,
    flags: Flags,
    from_promotion: Bool,
  )
}

/// Where a character in the world is reached, and the watch on that connection.
@internal
pub type Presence {
  Presence(connection: ConnectionId, watch: WatchId)
}

/// An invite waiting for the invitee's answer.
@internal
pub type Invite {
  Invite(from: Card, to: Card)
}

/// A join request waiting for the leader's answer.
@internal
pub type JoinRequest {
  JoinRequest(requester: Card, group: GroupId)
}

/// Who is in the world, the groups and who is in each, the invites by number and by invitee
/// (one each), the join requests, and the next number for a group, an invite, a request or a
/// watch.
pub opaque type State {
  State(
    settings: Settings,
    online: Dict(Identity, Presence),
    groups: Dict(GroupId, Roster),
    member_of: Dict(Identity, GroupId),
    invites: Dict(InviteId, Invite),
    invite_of_target: Dict(Identity, InviteId),
    requests: Dict(Token, JoinRequest),
    next_number: Int,
  )
}

/// The rule as its service shell runs it.
pub fn rule() -> step.QuietServiceRule(Settings, State, Message, Delivery) {
  Rule(
    name: rule_name,
    settings: Settings(invite_ms: 30_000, max_size: 5),
    new:,
    step:,
  )
}

/// No player in the world and no group.
pub fn new(settings: Settings) -> State {
  State(
    settings:,
    online: dict.new(),
    groups: dict.new(),
    member_of: dict.new(),
    invites: dict.new(),
    invite_of_target: dict.new(),
    requests: dict.new(),
    next_number: 1,
  )
}

/// One input in, the new state and what the shell must do out.
pub fn step(
  state state: State,
  input input: QuietServiceInput(Message),
) -> #(State, QuietServiceStep(Delivery)) {
  case input.event {
    Stopping(..) -> #(state, Effects([Stop]))
    step.OwnEvent(..) | step.WatchEnded(..) -> #(state, Effects([]))
  }
}
