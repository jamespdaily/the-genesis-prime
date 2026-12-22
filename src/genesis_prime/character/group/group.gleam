//// A character's side of its group (genesis_prime/platform/groups/groups_rule): what its
//// connection holds to write the group frames, and to close them when the service is lost.
////
//// ```
//// enter the world ──▶ Watch(Groups) = Up, tell Present
//// Up ── the watch ends Crashed ──▶ clear the client's view, Down, start the retry timer
//// Down ── the retry timer ──▶ Up, tell Present
//// Up ── the watch ends Stopped ──▶ nothing (the server is stopping)
//// camp ──▶ tell Absent, Unwatched
//// ```
////
//// A map change and a map crash keep all of it; a camp clears it.

import genesis_prime/data/message/group_invite.{type GroupInvite}
import genesis_prime/data/message/group_invite_response.{
  type GroupInviteResponse,
}
import genesis_prime/data/message/group_kick.{type GroupKick}
import genesis_prime/data/message/group_leave.{type GroupLeave}
import genesis_prime/data/message/group_promote.{type GroupPromote}
import genesis_prime/data/message/group_request_answer.{type GroupRequestAnswer}
import genesis_prime/data/message/group_request_join.{type GroupRequestJoin}
import genesis_prime/platform/groups/groups_rule.{
  type Addressed, type Card, type GroupId, type Identity, type InviteId,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type EndKind, type LogLevel, type WatchId,
}
import genesis_prime/shared/group/group_tell
import gleam/option.{type Option, None}

/// The number of the first watch a character's group feature opens: above the chat's and below
/// the friend invites'.
const first_watch = 500_000_000

/// The watch on the groups service: none before the character entered the world, open, or lost
/// while the retry timer runs. `me` is the character the service was told of.
pub type ServiceWatch {
  Unwatched
  Up(watch: WatchId, me: Identity)
  Down(me: Identity)
}

/// The invite the client shows: its number and the inviter's name, which the 0x41d that closes
/// it carries.
pub type OpenInvite {
  OpenInvite(invite: InviteId, inviter: String)
}

/// Which of the two tells to another player's connection was sent.
pub type Asking {
  Inviting
  AskingToJoin
}

/// A tell to the connection of the player `name`, under the watch `watch`: a watch that ends
/// shows that no player holds the name.
pub type PeerTell {
  PeerTell(watch: WatchId, name: String, asking: Asking)
}

/// The group the client shows, the invite it shows, the watch on the service, the tells to
/// other connections and the number of the next watch.
pub type State {
  State(
    service: ServiceWatch,
    group: Option(GroupId),
    invite: Option(OpenInvite),
    told: List(PeerTell),
    next_watch: Int,
  )
}

/// What the client asked of its group.
pub type Asked {
  /// 0x416.
  Invites(invite: GroupInvite)
  /// 0x422.
  AsksToJoin(request: GroupRequestJoin)
  /// 0x41a.
  AnswersInvite(response: GroupInviteResponse)
  /// 0x42b.
  Leaves(leave: GroupLeave)
  /// 0x428.
  Kicks(kick: GroupKick)
  /// 0x446.
  Promotes(promote: GroupPromote)
  /// 0x453.
  AnswersRequest(answer: GroupRequestAnswer)
}

/// What the feature reads of the character and its connection: its own card, the realm's name
/// and the ids of the characters of this realm it ignores.
pub type Player {
  Player(
    connection: ConnectionId,
    card: Card,
    realm_name: String,
    ignored: List(Int),
  )
}

/// What the connection carries out for the group feature.
pub type ShellEffect {
  Watch(watch: WatchId, target: step.Address)
  Unwatch(watch: WatchId)
  /// Tell the groups service, through the watch on it.
  TellGroups(watch: WatchId, message: groups_rule.Message)
  /// Tell the connection of the player the watch `watch` names.
  TellPeer(watch: WatchId, tell: group_tell.Tell)
  /// Tell the connection that sent a tell.
  TellConnection(to: ConnectionId, tell: group_tell.Tell)
  StartsRetry(after_ms: Int)
  CancelsRetry
}

/// What one step of the feature decided, in order.
pub type Effect {
  Log(level: LogLevel, text: String)
  Send(frame: Frame)
  Shell(effect: ShellEffect)
}

/// A character that has not entered the world: no group, no invite, nothing watched.
pub fn new() -> State {
  State(
    service: Unwatched,
    group: None,
    invite: None,
    told: [],
    next_watch: first_watch,
  )
}

/// The character `me` entered the world.
pub fn entered(
  group group: State,
  connection _connection: ConnectionId,
  me _me: Identity,
) -> #(State, List(Effect)) {
  #(group, [])
}

/// The character left the world for character select.
pub fn left(
  group group: State,
  connection _connection: ConnectionId,
) -> #(State, List(Effect)) {
  #(group, [])
}

/// The client asked something of its group.
pub fn asked(
  group group: State,
  player _player: Player,
  asked _asked: Asked,
) -> #(State, List(Effect)) {
  #(group, [])
}

/// Another player's connection told this one of an invite or a join request.
pub fn told(
  group group: State,
  player _player: Player,
  tell _tell: group_tell.Tell,
) -> #(State, List(Effect)) {
  #(group, [])
}

/// The groups service sent a delivery.
pub fn delivered(
  group group: State,
  addressed _addressed: Addressed,
) -> #(State, List(Effect)) {
  #(group, [])
}

/// A watch ended; `Error(Nil)` when it is none of the feature's.
pub fn watch_ended(
  group _group: State,
  watch _watch: WatchId,
  end _end: EndKind,
) -> Result(#(State, List(Effect)), Nil) {
  Error(Nil)
}

/// The retry timer fired.
pub fn retry_due(
  group group: State,
  connection _connection: ConnectionId,
) -> #(State, List(Effect)) {
  #(group, [])
}
