//// The groups service's rule: every group on the server, held in memory, and the invites and
//// join requests waiting. A group is one of at most 5 players (`GroupDisplay.sizes`). The one
//// process takes tells only and asks no process; each connection's group feature watches it
//// (`step.Groups`), tells it a `Message` and turns each `Delivery` into the client's frames.
////
//// A tell goes to the process the connection's watch found, never to whatever holds the name,
//// so none from before a restart reaches the new service, whose invite and request numbers
//// start at 1 again; a group's number is not used again while the node runs (`group_id`). Each
//// `Message` names its connection, and the service drops one whose connection is not the
//// character's present one. Each delivery names its character (`Addressed`): a camp keeps the
//// connection, which drops what is for a character it no longer plays.
////
//// ```
//// invite:  inviter conn ── group_tell.Invite ──▶ invitee conn ── Offer ──▶ groups
////          groups ── Invited ──▶ invitee; InviteResult(Sent) ──▶ inviter
////          (the invitee ignores the inviter: NotDelivered ──▶ inviter, nothing reaches groups)
//// accept:  Answer ──▶ groups ── Joined ──▶ the joiner, and the inviter if it had no group
////                            ── Added ──▶ other members; InviteResult(Accepted) ──▶ inviter
//// say:     Said ──▶ groups ── SayAnswered ──▶ speaker; Heard ──▶ the other members
//// expiry:  timer ──▶ InviteResult(ExpiredInviter) ──▶ inviter; (ExpiredInvitee) ──▶ invitee
//// join:    Request ──▶ groups ── JoinRequested ──▶ leader; leader's Reply ──▶ groups
//// values:  Report ──▶ groups ── ReportTaken ──▶ the reporter
////          news timer ──▶ MemberNews ──▶ each other member in the world
//// leave:   Leave ──▶ Left(Left) ──▶ leaver; Removed ──▶ the others
//// disband: Disband ──▶ Left(Disband) ──▶ every member
//// camp:    Absent ──▶ FlagsChanged(disconnected) ──▶ others; Present ──▶ Joined ──▶ it
//// no group: Present ──▶ NoGroup ──▶ it, only when it awaits an answer
//// a member's connection ends `Crashed` ──▶ FlagsChanged(disconnected) ──▶ others
//// ```
////
//// The service holds the values each member in the world last reported. A report, a join, a
//// return or a removal marks the members whose values are news and starts one timer, which
//// sends each member what is marked, read from the groups as they are then. A report from another
//// place marks the whole group.
////
//// What fails, and what a client sees:
//// - **The service restarts**, every group lost: each member's connection sends itself out with
////   reason RemovedByServer, closes an open invite with ExpiredInvitee and tells `Present`
////   again. A watch that ends `Stopped` (the server stopping) sends nothing. The values held
////   are lost with the groups.
//// - **The service is not running** (its supervisor gave up): the connection answers an invite
////   or a join request with Busy, a guess; no connection ends.
//// - **A member's connection ends** `Crashed` (a crash or a logout): the member keeps its place
////   and gets the disconnected flag. `Stopped`: nothing is sent.
//// - **An invite expires while its answer is on the way:** the mailbox's order decides.
//// - **A second invite** to the same character: Pending from the same inviter, IsInvited from
////   another. **The inviter leaves** with one pending: it ends with ExpiredInvitee.
//// - **A join request** while another waits for that group: Busy. **The lead passes**, or
////   another connection takes a character's place: the requests that lose their window end.
//// - **An answer to no invite** is logged and ignored.
//// - **Every member of a group is out of the world:** the group is dropped.

import genesis_prime/data/message/chat_format.{type ChatFormat}
import genesis_prime/data/message/group_action_result.{type GroupActionResult}
import genesis_prime/data/message/group_character.{type GroupCharacter}
import genesis_prime/data/message/group_remove_reason.{type GroupRemoveReason}
import genesis_prime/data/message/group_result.{type GroupResult}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/step/step.{
  type ConnectionId, type LogLevel, type Now, type QuietServiceInput,
  type QuietServiceStep, type TimerId, type WatchId, CancelServiceTimer,
  Connection, Effects, Log, LogInfo, LogLine, LogWarning, OwnEffect, Rule,
  StartServiceTimer, Stop, Stopping, TimerId, Unwatch, Watch, WatchId,
}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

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

/// The leader's flags, `can_invite` and `can_kick`: a guess that only the leader holds them.
const leader_flags: Flags = 6

/// How many groups one start of the service has ids for (`group_id`): 2^24.
const groups_a_start = 16_777_216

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
/// countdown is for display only), the most members a group holds (`GroupDisplay.sizes`), how
/// long changed values wait to be sent together, a guess the server makes (the client gives no
/// rate), the number of this start of the service, higher than every earlier start's in the
/// node, and the finder's ready window, wait for a full team and role check
/// (`finder_rule.Settings`).
pub type Settings {
  Settings(
    invite_ms: Int,
    max_size: Int,
    news_ms: Int,
    start: Int,
    ready_ms: Int,
    short_ms: Int,
    role_ms: Int,
  )
}

/// A party line and what it shows of its speaker, whose identity the command and the delivery
/// carry beside it: the speaker's unit and the map run it is in, and the line's text with the
/// formats its readers are told. The chat's own `Speaker` and `Line` are in `shared`, which
/// `code_rule/import_rule` bars a platform module from.
pub type Spoken {
  Spoken(
    name: String,
    faction_id: Int,
    unit_id: Int,
    map: MapId,
    incarnation: Int,
    text: List(Int),
    formats: List(ChatFormat),
  )
}

/// What of a member changes as it plays, as its unit reports it for 0x466 and 0x469: its
/// level and path, its bars, where it stands and whether it is in combat.
pub type MemberValues {
  MemberValues(
    level: Int,
    path: Int,
    health: Int,
    max_health: Int,
    shield: Int,
    max_shield: Int,
    interrupt_armor: Int,
    /// -1 is armor nothing wears down, as property 44 gives it.
    max_interrupt_armor: Int,
    absorption: Int,
    max_absorption: Int,
    mana: Float,
    max_mana: Float,
    world_id: Int,
    world_zone_id: Int,
    x: Float,
    y: Float,
    z: Float,
    in_combat: Bool,
    /// Whether the member's own client has loaded its terrain in this stay and said the zone it
    /// stands in (`opcode.0xf2`). No other member is sent it.
    terrain_loaded: Bool,
  )
}

/// One member whose values the service sends another, as the member last reported them.
pub type Changed {
  Changed(member: Identity, values: MemberValues)
}

/// What a connection tells the service. A tell carries no sender, so the teller names its
/// connection, and its command names its own character.
pub type Message {
  Message(connection: ConnectionId, command: Command)
}

/// What the teller's character does. The teller fills in its own character: `card`,
/// `identity`, `Offer.to`, `Request.member`, `Answer.card` or `from`.
pub type Command {
  /// The character entered the world from character select. A second one from the same
  /// connection changes nothing; one from another connection replaces the first and takes a
  /// new watch, and the old watch's end is told apart by its `WatchId`. A character in a
  /// group is shown it (`Joined`); one in none is told so (`NoGroup`) only when
  /// `awaits_answer`.
  Present(card: Card, awaits_answer: Bool)
  /// The character left the world for character select.
  Absent(identity: Identity)
  /// An invite that passed the invitee's ignore check; `to` is the invitee's own card.
  Offer(from: Card, to: Card)
  /// A join request that passed the ignore check of the member it names.
  Request(requester: Card, member: Card)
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
  /// A party line (0x1c3, type 7) for the group `group`, numbered `request` by its connection,
  /// which `SayAnswered` names.
  Said(from: Identity, group: GroupId, request: Int, spoken: Spoken)
  /// The character's values as its unit gives them now, numbered `request` by its
  /// connection, which `ReportTaken` names.
  Report(from: Identity, request: Int, values: MemberValues)
  /// What the character of `card` asks of the group finder (`finder_rule`).
  Finds(card: Card, ask: finder_rule.Ask(Identity))
}

/// What the service sends a connection: a `Delivery` for the character `to`.
pub type Addressed {
  Addressed(to: Identity, delivery: Delivery)
}

/// What one of a connection's characters is sent, one for each frame its group feature writes.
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
  /// 0x427: the group; the member the receiver is, is the envelope's `to`.
  Joined(roster: Roster)
  /// 0x405: `order` is the new member's place in the group, counted from 0.
  Added(group: GroupId, member: Member, order: Int)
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
  /// The answer to the receiver's `Said` of the number `request`: whether the members were
  /// sent the line.
  SayAnswered(request: Int, accepted: Bool)
  /// Another member's party line, said to the group `group`.
  Heard(group: GroupId, from: Identity, spoken: Spoken)
  /// The answer to a `Present` that awaits one, of a character that is in no group.
  NoGroup
  /// The service took the receiver's `Report` of the number `request`.
  ReportTaken(request: Int)
  /// The values of other members of the group that changed, in the roster's order.
  MemberNews(group: GroupId, members: List(Changed))
  /// What the receiver is told of its place in the group finder.
  Finder(notice: finder_rule.Notice(Identity))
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

/// A join request waiting for the leader's answer; `asked` is the member the requester named.
@internal
pub type JoinRequest {
  JoinRequest(requester: Card, asked: Card, group: GroupId)
}

/// Who is in the world, the groups and who is in each, the invites by number and by invitee
/// (one each), the join requests, the next number for an invite, a request, a watch or a news
/// timer, the groups made since the start, the values each member in the world last reported,
/// the members whose values wait to be sent and the number of the timer they wait for.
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
    groups_made: Int,
    values: Dict(Identity, MemberValues),
    marked: Set(Identity),
    news_timer: Option(Int),
    finder: finder_rule.State(Identity, Card),
  )
}

/// The rule as its service shell runs it, for the start numbered `start`.
pub fn rule(
  start start: Int,
) -> step.QuietServiceRule(Settings, State, Message, Addressed) {
  Rule(
    name: rule_name,
    settings: Settings(
      invite_ms: 30_000,
      max_size: 5,
      news_ms: 1000,
      start:,
      // `GameFormula.618`.
      ready_ms: 60_000,
      short_ms: finder_rule.short_wait_ms,
      role_ms: finder_rule.role_check_ms,
    ),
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
    groups_made: 0,
    values: dict.new(),
    marked: set.new(),
    news_timer: None,
    finder: finder_rule.new(finder_rule.Settings(
      team_size: settings.max_size,
      ready_ms: settings.ready_ms,
      short_ms: settings.short_ms,
      role_ms: settings.role_ms,
    )),
  )
}

/// Where the finder holds the character, for a property over the whole state.
@internal
pub fn finder_place(
  state state: State,
  identity identity: Identity,
) -> finder_rule.Held {
  finder_rule.held(state: state.finder, player: identity)
}

/// Each grouped character's group and every group, for a property over the whole state.
@internal
pub fn membership(
  state state: State,
) -> #(Dict(Identity, GroupId), List(Roster)) {
  #(state.member_of, dict.values(state.groups))
}

type Out =
  step.Effect(step.ServiceEffect(Addressed))

/// The new state and the effects that bring the clients up to it.
type Done =
  #(State, List(Out))

/// One input in, the new state and what the shell must do out.
pub fn step(
  state state: State,
  input input: QuietServiceInput(Message),
) -> #(State, QuietServiceStep(Addressed)) {
  case input.event {
    Stopping(..) -> #(state, Effects([Stop]))
    step.OwnEvent(step.Started) -> #(state, Effects([]))
    step.OwnEvent(step.Told(message:)) ->
      stepped(told(state:, message:, now: input.now))
    step.OwnEvent(step.ServiceTimerFired(timer:)) ->
      stepped(timer_fired(state:, timer:, now: input.now))
    step.WatchEnded(watch:, end:) -> stepped(watch_ended(state:, watch:, end:))
    step.OwnEvent(step.Asked(..)) ->
      panic as "the groups service takes tells only; nothing asks it"
    step.OwnEvent(step.ServiceAnswered(..)) ->
      panic as "the groups service makes no ask, so no outcome comes to it"
    step.OwnEvent(step.CreatureNotStarted(..))
    | step.OwnEvent(step.UnitNotStarted(..))
    | step.OwnEvent(step.UnitStarted(..)) ->
      panic as "the groups service starts no creature and no unit"
  }
}

fn stepped(done: Done) -> #(State, QuietServiceStep(Addressed)) {
  #(done.0, Effects(done.1))
}

/// Runs `next` on the state `done` left and puts its effects after those of `done`.
fn then(done: Done, next: fn(State) -> Done) -> Done {
  let #(state, after) = next(done.0)
  #(state, list.append(done.1, after))
}

fn told(state state: State, message message: Message, now now: Now) -> Done {
  let Message(connection:, command:) = message
  let from_present = fn(identity, next: fn() -> Done) {
    case dict.get(state.online, identity) {
      Ok(Presence(connection: held, ..)) if held == connection -> next()
      _ -> #(state, [
        log(
          LogInfo,
          "the groups service dropped "
            <> command_name(command)
            <> " from a connection that is not the character's",
        ),
      ])
    }
  }
  case command {
    Present(card:, awaits_answer:) ->
      present(state:, card:, connection:, awaits_answer:, now:)
    Absent(identity:) ->
      from_present(identity, fn() { absent(state:, identity:) })
    Offer(from:, to:) ->
      from_present(to.identity, fn() { offer(state:, from:, to:) })
    Request(requester:, member:) ->
      from_present(member.identity, fn() {
        request(state:, requester:, asked: member)
      })
    Answer(invite:, accept:, card:) ->
      from_present(card.identity, fn() {
        answer(state:, id: invite, accept:, card:)
      })
    Reply(from:, token:, accept:) ->
      from_present(from, fn() { reply(state:, from:, token:, accept:) })
    Leave(from:, group:) ->
      from_present(from, fn() { leave(state:, from:, group:, now:) })
    Disband(from:, group:) ->
      from_present(from, fn() { disband(state:, from:, group:, now:) })
    Kick(from:, group:, member:) ->
      from_present(from, fn() { kick(state:, from:, group:, member:) })
    Promote(from:, group:, member:) ->
      from_present(from, fn() { promote(state:, from:, group:, member:) })
    Said(from:, group:, request:, spoken:) ->
      from_present(from, fn() { said(state:, from:, group:, request:, spoken:) })
    Report(from:, request:, values:) ->
      from_present(from, fn() { reported(state:, from:, request:, values:) })
    Finds(card:, ask:) ->
      from_present(card.identity, fn() { found(state:, card:, ask:, now:) })
  }
}

fn command_name(command command: Command) -> String {
  case command {
    Present(..) -> "Present"
    Absent(..) -> "Absent"
    Offer(..) -> "Offer"
    Request(..) -> "Request"
    Answer(..) -> "Answer"
    Reply(..) -> "Reply"
    Leave(..) -> "Leave"
    Disband(..) -> "Disband"
    Kick(..) -> "Kick"
    Promote(..) -> "Promote"
    Said(..) -> "Said"
    Report(..) -> "Report"
    Finds(..) -> "Finds"
  }
}

// ---- who is in the world ----

/// Watches the character's connection and shows it its group, which keeps the card it came
/// with. A second `Present` from the connection it is on changes nothing. One from another
/// connection first ends what waits on the old one.
fn present(
  state state: State,
  card card: Card,
  connection connection: ConnectionId,
  awaits_answer awaits_answer: Bool,
  now now: Now,
) -> Done {
  let identity = card.identity
  let held = dict.get(state.online, identity)
  case held {
    Ok(Presence(connection: same, ..)) if same == connection -> #(state, [])
    _ -> {
      let #(state, ended) = case held {
        Ok(_) -> replaced(state:, identity:)
        Error(Nil) -> #(state, [])
      }
      let #(state, number) = numbered(state)
      let watch = WatchId(number)
      let online =
        dict.insert(state.online, identity, Presence(connection:, watch:))
      #(State(..state, online:), [
        Watch(watch:, target: Connection(connection)),
        ..ended
      ])
      |> then(rejoin(_, card, awaits_answer))
      |> then(finding(_, finder_rule.shown(_, identity, now)))
    }
  }
}

/// The character left for character select.
fn absent(state state: State, identity identity: Identity) -> Done {
  forget_connection(state:, identity:)
  |> then(offline(_, identity))
}

/// Another connection takes the character's place. The windows of what waits on it are on
/// the old client, so its invites, its join request and the request shown to it as leader
/// end.
fn replaced(state state: State, identity identity: Identity) -> Done {
  use state <- then(forget_connection(state:, identity:))
  use state <- then(
    finding(state, finder_rule.gone(_, identity, replaced: True)),
  )
  use state <- then(cancel_waiting(state, identity))
  cancel_requests(state, fn(request) {
    result.map(dict.get(state.groups, request.group), fn(roster) {
      roster.leader
    })
    == Ok(identity)
  })
}

/// The character's connection is watched no more, and nothing is sent to it.
fn forget_connection(state state: State, identity identity: Identity) -> Done {
  let unwatched = case dict.get(state.online, identity) {
    Ok(presence) -> [Unwatch(presence.watch)]
    Error(Nil) -> []
  }
  let online = dict.delete(state.online, identity)
  #(State(..state, online:), unwatched)
}

/// A connection that crashed leaves its member in the group, flagged; a stopping server
/// sends nothing.
fn watch_ended(
  state state: State,
  watch watch: WatchId,
  end end: step.EndKind,
) -> Done {
  let watched =
    state.online
    |> dict.to_list
    |> list.find(fn(entry) { { entry.1 }.watch == watch })
  case watched {
    Error(Nil) -> #(state, [])
    Ok(#(identity, _)) -> {
      let state = State(..state, online: dict.delete(state.online, identity))
      case end {
        step.Stopped -> #(state, [])
        step.Crashed -> offline(state, identity)
      }
    }
  }
}

/// The character's group, if it has one, takes its card as it is now and is shown to it, and
/// its disconnected flag is cleared for the others. A character with no group is told so when
/// it awaits an answer.
fn rejoin(state: State, card: Card, awaits_answer: Bool) -> Done {
  let identity = card.identity
  case group_of(state:, identity:) {
    Error(Nil) -> {
      let told = case awaits_answer {
        True -> send(state:, to: identity, delivery: NoGroup)
        False -> []
      }
      #(state, told)
    }
    Ok(roster) -> {
      let was_offline = has(flags_of(roster, identity), disconnected)
      let roster =
        with_member(roster, identity, fn(member) {
          Member(
            card:,
            flags: int.bitwise_and(member.flags, int.bitwise_not(disconnected)),
          )
        })
      let state = put_group(state:, roster:)
      let others = others_than(roster, identity)
      let cleared = case was_offline {
        True ->
          to_members(
            state:,
            members: others,
            delivery: flags_change(roster:, identity:, from_promotion: False),
          )
        False -> []
      }
      #(
        state,
        list.append(
          send(state:, to: identity, delivery: Joined(roster:)),
          cleared,
        ),
      )
      |> then(mark_group(_, roster.group))
    }
  }
}

/// The character has left the world: its member is flagged, its values are held no more, what
/// waits on it ends and a group with no member in the world is dropped.
fn offline(state: State, identity: Identity) -> Done {
  let state = forget_values(state:, identity:)
  let flagged = case group_of(state:, identity:) {
    Error(Nil) -> #(state, [])
    Ok(roster) -> {
      let roster = with_flags(roster, identity, int.bitwise_or(_, disconnected))
      let state = put_group(state:, roster:)
      #(
        state,
        to_members(
          state:,
          members: roster.members,
          delivery: flags_change(roster:, identity:, from_promotion: False),
        ),
      )
      |> then(drop_if_nobody_is_here(_, roster.group))
    }
  }
  flagged
  |> then(finding(_, finder_rule.gone(_, identity, replaced: False)))
  |> then(cancel_waiting(_, identity))
}

/// Ends the invites to and from the character, and its own join request.
fn cancel_waiting(state: State, identity: Identity) -> Done {
  use state <- then(
    cancel_invites(state, fn(invite) {
      invite.from.identity == identity || invite.to.identity == identity
    }),
  )
  cancel_requests(state, fn(request) { request.requester.identity == identity })
}

// ---- invites ----

/// An invite that the invitee's connection has passed on: held and shown to both, or
/// refused to the inviter.
fn offer(state state: State, from from: Card, to to: Card) -> Done {
  let refused = {
    use <- bool.guard(
      from.identity == to.identity,
      Error(group_result.NoInvitingSelf),
    )
    use Nil <- result.try(join_refusal(
      state:,
      inviter: from.identity,
      invitee: to.identity,
    ))
    invite_refusal(state:, inviter: from.identity, invitee: to.identity)
  }
  use <- still_here(
    state:,
    sender: from.identity,
    or_log: "the groups service dropped an invite: the inviter is gone",
  )
  case refused {
    Error(result) -> #(
      state,
      send(
        state:,
        to: from.identity,
        delivery: InviteResult(name: to.details.name, result:),
      ),
    )
    Ok(Nil) -> store_invite(state:, from:, to:)
  }
}

/// Goes on only while the character that sent the message is in the world: a tell from
/// another connection can reach the service after the character left.
fn still_here(
  state state: State,
  sender sender: Identity,
  or_log line: String,
  next next: fn() -> Done,
) -> Done {
  use <- bool.lazy_guard(!dict.has_key(state.online, sender), fn() {
    #(state, [log(LogInfo, line)])
  })
  next()
}

/// Why `invitee` cannot join the inviter's group, or the group the two would make.
fn join_refusal(
  state state: State,
  inviter inviter: Identity,
  invitee invitee: Identity,
) -> Result(Nil, GroupResult) {
  let inviting = case group_of(state:, identity: inviter) {
    Error(Nil) -> Ok(Nil)
    Ok(roster) ->
      case full(roster), has(flags_of(roster, inviter), can_invite) {
        True, _ -> Error(group_result.Full)
        False, False -> Error(group_result.NoPermissions)
        False, True -> Ok(Nil)
      }
  }
  use Nil <- result.try(inviting)
  case dict.has_key(state.member_of, invitee) {
    True -> Error(group_result.Grouped)
    False -> Ok(Nil)
  }
}

/// Why no invite can be held from `inviter` to `invitee`: one waits for the invitee, or the
/// invitee's own waits for the inviter.
fn invite_refusal(
  state state: State,
  inviter inviter: Identity,
  invitee invitee: Identity,
) -> Result(Nil, GroupResult) {
  case inviter_of(state:, invitee:), inviter_of(state:, invitee: inviter) {
    Ok(held), _ if held == inviter -> Error(group_result.Pending)
    Ok(_), _ -> Error(group_result.IsInvited)
    Error(Nil), Ok(back) if back == invitee -> Error(group_result.InvitedYou)
    Error(Nil), _ -> Ok(Nil)
  }
}

/// Who sent the invite that waits for `invitee`.
fn inviter_of(
  state state: State,
  invitee invitee: Identity,
) -> Result(Identity, Nil) {
  use id <- result.try(dict.get(state.invite_of_target, invitee))
  use invite <- result.map(dict.get(state.invites, id))
  invite.from.identity
}

fn store_invite(state state: State, from from: Card, to to: Card) -> Done {
  let #(state, number) = numbered(state)
  let id = InviteId(number)
  let state =
    State(
      ..state,
      invites: dict.insert(state.invites, id, Invite(from:, to:)),
      invite_of_target: dict.insert(state.invite_of_target, to.identity, id),
    )
  let shown = case group_of(state:, identity: from.identity) {
    Error(Nil) ->
      Invited(invite: id, leader_index: 0, inviter_index: 0, members: [from])
    Ok(roster) ->
      Invited(
        invite: id,
        leader_index: index_of(roster, roster.leader),
        inviter_index: index_of(roster, from.identity),
        members: list.map(roster.members, fn(member) { member.card }),
      )
  }
  let sent = InviteResult(name: to.details.name, result: group_result.Sent)
  #(
    state,
    list.flatten([
      [start_timer(number:, after_ms: state.settings.invite_ms)],
      send(state:, to: to.identity, delivery: shown),
      send(state:, to: from.identity, delivery: sent),
    ]),
  )
}

/// The invitee's answer. An accept is checked again, since the invite may have waited.
fn answer(
  state state: State,
  id id: InviteId,
  accept accept: Bool,
  card card: Card,
) -> Done {
  case dict.get(state.invites, id) {
    Ok(Invite(from:, to:)) if to.identity == card.identity -> {
      let state = take_invite(state:, id:, invitee: card.identity)
      let InviteId(number) = id
      let tell_inviter = fn(state: State, result) {
        let delivery = InviteResult(name: card.details.name, result:)
        #(state, send(state:, to: from.identity, delivery:))
      }
      let refusal =
        join_refusal(state:, inviter: from.identity, invitee: card.identity)
      #(state, [cancel_timer(number)])
      |> then(fn(state) {
        case accept, refusal {
          False, _ -> tell_inviter(state, group_result.Declined)
          True, Error(result) -> tell_inviter(state, result)
          True, Ok(Nil) ->
            join(state:, inviter: from, card:)
            |> then(tell_inviter(_, group_result.Accepted))
        }
      })
    }
    _ -> #(state, [
      log(LogInfo, "the groups service ignored an answer to no invite"),
    ])
  }
}

fn take_invite(
  state state: State,
  id id: InviteId,
  invitee invitee: Identity,
) -> State {
  State(
    ..state,
    invites: dict.delete(state.invites, id),
    invite_of_target: dict.delete(state.invite_of_target, invitee),
  )
}

/// Ends the invite, if it still waits, and tells both sides it expired.
fn end_invite(state: State, id: InviteId) -> Done {
  case dict.get(state.invites, id) {
    Error(Nil) -> #(state, [])
    Ok(Invite(from:, to:)) -> {
      let state = take_invite(state:, id:, invitee: to.identity)
      let to_inviter =
        InviteResult(name: to.details.name, result: group_result.ExpiredInviter)
      let to_invitee =
        InviteResult(
          name: from.details.name,
          result: group_result.ExpiredInvitee,
        )
      #(
        state,
        list.append(
          send(state:, to: from.identity, delivery: to_inviter),
          send(state:, to: to.identity, delivery: to_invitee),
        ),
      )
    }
  }
}

/// Ends each waiting invite `which` picks, and its timer.
fn cancel_invites(state: State, which: fn(Invite) -> Bool) -> Done {
  state.invites
  |> dict.filter(fn(_, invite) { which(invite) })
  |> dict.keys
  |> list.fold(#(state, []), fn(done, id) {
    let InviteId(number) = id
    done
    |> then(fn(state) { #(state, [cancel_timer(number)]) })
    |> then(end_invite(_, id))
  })
}

// ---- join requests ----

fn request(
  state state: State,
  requester requester: Card,
  asked asked: Card,
) -> Done {
  use <- still_here(
    state:,
    sender: requester.identity,
    or_log: "the groups service dropped a join request: the requester is gone",
  )
  let tell_requester = fn(result) {
    let delivery = RequestResult(name: asked.details.name, result:)
    send(state:, to: requester.identity, delivery:)
  }
  let allowed =
    request_refusal(
      state:,
      requester: requester.identity,
      asked: asked.identity,
    )
  case allowed {
    Error(result) -> #(state, tell_requester(result))
    Ok(roster) -> {
      let #(state, number) = numbered(state)
      let token = Token(number)
      let waiting = JoinRequest(requester:, asked:, group: roster.group)
      let state =
        State(..state, requests: dict.insert(state.requests, token, waiting))
      let shown = JoinRequested(token:, requester:)
      #(
        state,
        list.flatten([
          [start_timer(number:, after_ms: state.settings.invite_ms)],
          send(state:, to: roster.leader, delivery: shown),
          tell_requester(group_result.SentToLeader),
        ]),
      )
    }
  }
}

/// The group `requester` may ask to join by naming `asked`, or why it may not.
fn request_refusal(
  state state: State,
  requester requester: Identity,
  asked asked: Identity,
) -> Result(Roster, GroupResult) {
  use <- bool.guard(requester == asked, Error(group_result.NoInvitingSelf))
  use roster <- result.try(
    group_of(state:, identity: asked)
    |> result.replace_error(group_result.GroupNotFound),
  )
  use <- bool.guard(
    dict.has_key(state.member_of, requester),
    Error(group_result.Grouped),
  )
  let waits = fn(which) { list.any(dict.values(state.requests), which) }
  use <- bool.guard(
    waits(fn(waiting) { waiting.requester.identity == requester }),
    Error(group_result.Pending),
  )
  let invited_by_it = case inviter_of(state:, invitee: requester) {
    Ok(inviter) -> dict.get(state.member_of, inviter) == Ok(roster.group)
    Error(Nil) -> False
  }
  use <- bool.guard(invited_by_it, Error(group_result.InvitedYou))
  // The client keeps one request's token and one window (0x140602240, 0x140084a10,
  // GroupDisplay.lua `wndRequest`); Busy for a second is bezgelor's `request_member`.
  use <- bool.guard(
    waits(fn(waiting) { waiting.group == roster.group }),
    Error(group_result.Busy),
  )
  use <- bool.guard(full(roster), Error(group_result.Full))
  use <- bool.guard(
    !dict.has_key(state.online, roster.leader),
    Error(group_result.LeaderOffline),
  )
  Ok(roster)
}

/// The leader's answer to a join request.
fn reply(
  state state: State,
  from from: Identity,
  token token: Token,
  accept accept: Bool,
) -> Done {
  let waiting = {
    use request <- result.try(dict.get(state.requests, token))
    use roster <- result.map(dict.get(state.groups, request.group))
    #(request, roster)
  }
  case waiting {
    Ok(#(JoinRequest(requester:, asked:, ..), roster))
      if roster.leader == from
    -> {
      let state = State(..state, requests: dict.delete(state.requests, token))
      let Token(number) = token
      let tell = fn(state: State, to, name, result) {
        let delivery = RequestResult(name:, result:)
        #(state, send(state:, to:, delivery:))
      }
      let requester_name = requester.details.name
      #(state, [cancel_timer(number)])
      |> then(fn(state) {
        case
          accept,
          dict.has_key(state.member_of, requester.identity),
          full(roster)
        {
          False, _, _ ->
            tell(
              state,
              requester.identity,
              asked.details.name,
              group_result.Declined,
            )
          True, True, _ ->
            tell(state, from, requester_name, group_result.Grouped)
          True, False, True ->
            tell(state, from, requester_name, group_result.Full)
          True, False, False ->
            add_member(state:, roster:, card: requester)
            |> then(tell(
              _,
              requester.identity,
              asked.details.name,
              group_result.Accepted,
            ))
        }
      })
    }
    _ -> #(state, [
      log(
        LogWarning,
        "the groups service ignored an answer to a join request it does not hold for the sender",
      ),
    ])
  }
}

/// Ends the join request, if it still waits, and tells the leader and the requester it
/// expired.
fn end_request(state: State, token: Token) -> Done {
  case dict.get(state.requests, token) {
    Error(Nil) -> #(state, [])
    Ok(JoinRequest(requester:, asked:, group:)) -> {
      let state = State(..state, requests: dict.delete(state.requests, token))
      let to_leader = case dict.get(state.groups, group) {
        Error(Nil) -> []
        Ok(roster) -> {
          let delivery =
            RequestResult(
              name: requester.details.name,
              result: group_result.ExpiredInvitee,
            )
          send(state:, to: roster.leader, delivery:)
        }
      }
      let delivery =
        RequestResult(
          name: asked.details.name,
          result: group_result.ExpiredInviter,
        )
      #(
        state,
        list.append(to_leader, send(state:, to: requester.identity, delivery:)),
      )
    }
  }
}

/// Ends each waiting join request `which` picks, and its timer.
fn cancel_requests(state: State, which: fn(JoinRequest) -> Bool) -> Done {
  state.requests
  |> dict.filter(fn(_, request) { which(request) })
  |> dict.keys
  |> list.fold(#(state, []), fn(done, token) {
    let Token(number) = token
    done
    |> then(fn(state) { #(state, [cancel_timer(number)]) })
    |> then(end_request(_, token))
  })
}

/// The news timer sends what is marked, and the group finder takes the timers it numbered.
/// Any other is an invite's or a join request's: all are numbered from the counter they share
/// and their timer has that number, so it names at most one of them; an answered one's names
/// none.
fn timer_fired(state state: State, timer timer: TimerId, now now: Now) -> Done {
  let TimerId(number) = timer
  case state.news_timer == Some(number) {
    True -> send_news(State(..state, news_timer: None))
    False -> {
      let finder = finder_rule.numbering(state.finder, state.next_number)
      case finder_rule.timer(state: finder, number:, now:) {
        Ok(done) -> finder_decided(state, done)
        Error(Nil) ->
          end_invite(state, InviteId(number))
          |> then(end_request(_, Token(number)))
      }
    }
  }
}

// ---- the group ----

/// The invitee into the inviter's group, or into a new one the inviter leads.
fn join(state state: State, inviter inviter: Card, card card: Card) -> Done {
  case group_of(state:, identity: inviter.identity) {
    Ok(roster) -> add_member(state:, roster:, card:)
    Error(Nil) -> create_group(state:, leader: inviter, others: [card])
  }
}

/// A new group of `leader` and the `others`, each of whom leaves what it holds of the group
/// finder for a player alone.
fn create_group(
  state state: State,
  leader leader: Card,
  others others: List(Card),
) -> Done {
  let state = State(..state, groups_made: state.groups_made + 1)
  let roster =
    Roster(
      group: group_id(state),
      leader: leader.identity,
      max_size: state.settings.max_size,
      members: [
        Member(card: leader, flags: leader_flags),
        ..list.map(others, Member(card: _, flags: 0))
      ],
    )
  let identities = list.map([leader, ..others], fn(card) { card.identity })
  let member_of =
    list.fold(identities, state.member_of, fn(member_of, identity) {
      dict.insert(member_of, identity, roster.group)
    })
  let state = put_group(state: State(..state, member_of:), roster:)
  let delivery = Joined(roster:)
  #(state, to_members(state:, members: roster.members, delivery:))
  |> then(finding(_, finder_rule.joined(_, identities)))
}

fn add_member(
  state state: State,
  roster roster: Roster,
  card card: Card,
) -> Done {
  let member = Member(card:, flags: 0)
  let others = roster.members
  let roster = Roster(..roster, members: list.append(others, [member]))
  let member_of = dict.insert(state.member_of, card.identity, roster.group)
  let state = put_group(state: State(..state, member_of:), roster:)
  let added = Added(group: roster.group, member:, order: list.length(others))
  #(
    state,
    list.append(
      send(state:, to: card.identity, delivery: Joined(roster:)),
      to_members(state:, members: others, delivery: added),
    ),
  )
  |> then(mark_group(_, roster.group))
  |> then(finding(_, finder_rule.joined(_, identities(roster.members))))
}

/// Takes `identity` out of the group: the lead passes to the first to have joined, a group
/// of one disbands and the invites `identity` sent end.
fn remove_member(
  state state: State,
  roster roster: Roster,
  identity identity: Identity,
  reason reason: GroupRemoveReason,
) -> Done {
  let group = roster.group
  let remaining = others_than(roster, identity)
  let state = State(..state, member_of: dict.delete(state.member_of, identity))
  let state = forget_values(state:, identity:)
  let gone = send(state:, to: identity, delivery: Left(group:, reason:))
  let #(state, rest) = case remaining {
    [] | [_] -> {
      let disbanded = Left(group:, reason: group_remove_reason.Disband)
      #(state, to_members(state:, members: remaining, delivery: disbanded))
      |> then(drop_group(_, group))
    }
    [first, ..] -> {
      let removed = Removed(group:, member: identity, reason:)
      let kept = Roster(..roster, members: remaining)
      #(
        put_group(state:, roster: kept),
        to_members(state:, members: remaining, delivery: removed),
      )
      |> then(fn(state) {
        case identity == kept.leader {
          True -> pass_lead(state:, roster: kept, next: first.card.identity)
          False -> #(state, [])
        }
      })
      |> then(drop_if_nobody_is_here(_, group))
      // The indices shift with a member gone, so every member's values are news again.
      |> then(mark_group(_, group))
      |> then(finding(_, finder_rule.parted(_, identity)))
    }
  }
  #(state, list.append(gone, rest))
  |> then(cancel_invites(_, fn(invite) { invite.from.identity == identity }))
}

/// Makes `next` the leader: the join requests shown to the former leader end, its flags
/// move to `next`, and the group is told.
fn pass_lead(
  state state: State,
  roster roster: Roster,
  next next: Identity,
) -> Done {
  use state <- then(cancel_group_requests(state, roster.group))
  let former = roster.leader
  let changed =
    list.filter([former, next], fn(identity) { is_member(roster, identity) })
  let roster =
    Roster(..roster, leader: next)
    |> with_flags(former, int.bitwise_and(_, int.bitwise_not(leader_flags)))
    |> with_flags(next, int.bitwise_or(_, leader_flags))
  let state = put_group(state:, roster:)
  let deliveries = [
    Promoted(group: roster.group, leader: next),
    ..list.map(changed, fn(identity) {
      flags_change(roster:, identity:, from_promotion: True)
    })
  ]
  #(
    state,
    list.flat_map(deliveries, fn(delivery) {
      to_members(state:, members: roster.members, delivery:)
    }),
  )
}

fn members_of(state: State, group: GroupId) -> List(Member) {
  case dict.get(state.groups, group) {
    Ok(roster) -> roster.members
    Error(Nil) -> []
  }
}

fn identities(members: List(Member)) -> List(Identity) {
  list.map(members, fn(member) { member.card.identity })
}

/// Forgets the group, its members and the join requests for it, and tells the finder of
/// each member.
fn drop_group(state: State, group: GroupId) -> Done {
  let members = members_of(state, group)
  forget_group(state, group)
  |> then(all_parted(_, members))
}

/// Tells the finder that each of the members is out of its party.
fn all_parted(state: State, members: List(Member)) -> Done {
  list.fold(members, #(state, []), fn(done, member) {
    use state <- then(done)
    finding(state, finder_rule.parted(_, member.card.identity))
  })
}

/// Forgets the group, its members and the join requests for it.
fn forget_group(state: State, group: GroupId) -> Done {
  cancel_group_requests(state, group)
  |> then(fn(state) {
    let members = members_of(state, group)
    let state =
      list.fold(members, state, fn(state, member) {
        forget_values(state:, identity: member.card.identity)
      })
    let member_of =
      list.fold(members, state.member_of, fn(member_of, member) {
        case dict.get(member_of, member.card.identity) == Ok(group) {
          True -> dict.delete(member_of, member.card.identity)
          False -> member_of
        }
      })
    let groups = dict.delete(state.groups, group)
    #(State(..state, member_of:, groups:), [])
  })
}

fn drop_if_nobody_is_here(state: State, group: GroupId) -> Done {
  case dict.get(state.groups, group) {
    Ok(roster) -> {
      let here =
        list.any(roster.members, fn(member) {
          dict.has_key(state.online, member.card.identity)
        })
      case here {
        True -> #(state, [])
        False -> drop_group(state, group)
      }
    }
    Error(Nil) -> #(state, [])
  }
}

// ---- what a member asks of the group ----

fn leave(
  state state: State,
  from from: Identity,
  group group: GroupId,
  now now: Now,
) -> Done {
  case group_of(state:, identity: from) {
    Ok(roster) if roster.group == group -> {
      use state <- then(walking_out(state, from, now))
      remove_member(
        state:,
        roster:,
        identity: from,
        reason: group_remove_reason.Left,
      )
    }
    _ ->
      refuse(
        state:,
        from:,
        group:,
        member: from,
        result: group_action_result.InvalidGroup,
      )
  }
}

/// The group `from` leads, or why `from` is refused: `otherwise` for a member who does not
/// lead it.
fn led(
  state state: State,
  from from: Identity,
  group group: GroupId,
  otherwise otherwise: GroupActionResult,
) -> Result(Roster, GroupActionResult) {
  case group_of(state:, identity: from) {
    Ok(roster) if roster.group == group ->
      case roster.leader == from {
        True -> Ok(roster)
        False -> Error(otherwise)
      }
    _ -> Error(group_action_result.InvalidGroup)
  }
}

fn disband(
  state state: State,
  from from: Identity,
  group group: GroupId,
  now now: Now,
) -> Done {
  let otherwise = group_action_result.DisbandFailed
  case led(state:, from:, group:, otherwise:) {
    Error(result) -> refuse(state:, from:, group:, member: from, result:)
    Ok(roster) ->
      walking_out(state, from, now)
      |> then(ended_group(_, roster))
      |> then(all_parted(_, roster.members))
  }
}

/// Tells the finder that the player leaves its party of its own, before it is out.
fn walking_out(state: State, identity: Identity, now: Now) -> Done {
  finding(state, finder_rule.quits(
    state: _,
    player: identity,
    online: dict.has_key(state.online, _),
    now:,
  ))
}

/// Every member is told its group is disbanded, the invites its members sent end and the
/// group is forgotten, which the finder is not told of.
fn ended_group(state: State, roster: Roster) -> Done {
  let disbanded = Left(group: roster.group, reason: group_remove_reason.Disband)
  #(state, to_members(state:, members: roster.members, delivery: disbanded))
  |> then(
    cancel_invites(_, fn(invite) { is_member(roster, invite.from.identity) }),
  )
  |> then(forget_group(_, roster.group))
}

/// The players of a match in one party: the `others` leave the parties they are in, which the
/// finder is not told of, as it holds them matched, and join the group of the `party`, or make
/// a new one when that is empty.
fn formed(state: State, party: List(Card), others: List(Card)) -> Done {
  let left =
    list.fold(others, #(state, []), fn(done, card) {
      use state <- then(done)
      case group_of(state:, identity: card.identity) {
        Ok(roster) -> ended_group(state, roster)
        Error(Nil) -> #(state, [])
      }
    })
  use state <- then(left)
  case party, others {
    [], [leader, ..rest] -> create_group(state:, leader:, others: rest)
    [], [] -> #(state, [])
    [kept, ..], _ ->
      list.fold(others, #(state, []), fn(done, card) {
        use state <- then(done)
        case group_of(state:, identity: kept.identity) {
          Ok(roster) -> add_member(state:, roster:, card:)
          Error(Nil) -> #(state, [
            log(LogWarning, "a match's kept party was gone"),
          ])
        }
      })
  }
}

fn kick(
  state state: State,
  from from: Identity,
  group group: GroupId,
  member member: Identity,
) -> Done {
  let result = group_action_result.KickFailed
  case led(state:, from:, group:, otherwise: result) {
    Error(result) -> refuse(state:, from:, group:, member:, result:)
    Ok(_) if member == from ->
      refuse(state:, from:, group:, member:, result:)
      |> then(fn(state) {
        #(state, [
          log(LogWarning, "the groups service refused a kick of the sender"),
        ])
      })
    Ok(roster) ->
      // A player in the world of an unfinished match is put out by the match's vote alone.
      case is_member(roster, member), kept_for_a_vote(state, member) {
        True, False ->
          remove_member(
            state:,
            roster:,
            identity: member,
            reason: group_remove_reason.Kicked,
          )
        True, True | False, _ -> refuse(state:, from:, group:, member:, result:)
      }
  }
}

fn kept_for_a_vote(state: State, identity: Identity) -> Bool {
  dict.has_key(state.online, identity)
  && finder_rule.in_unfinished_match(state.finder, identity)
}

fn promote(
  state state: State,
  from from: Identity,
  group group: GroupId,
  member member: Identity,
) -> Done {
  let result = group_action_result.PromoteFailed
  case led(state:, from:, group:, otherwise: result) {
    Error(result) -> refuse(state:, from:, group:, member:, result:)
    Ok(roster) ->
      case member != from && is_member(roster, member) {
        True -> pass_lead(state:, roster:, next: member)
        False -> refuse(state:, from:, group:, member:, result:)
      }
  }
}

/// A party line: to each other member in the world, if the speaker is in the group it names.
fn said(
  state state: State,
  from from: Identity,
  group group: GroupId,
  request request: Int,
  spoken spoken: Spoken,
) -> Done {
  let answer = fn(accepted) {
    send(state:, to: from, delivery: SayAnswered(request:, accepted:))
  }
  case group_of(state:, identity: from) {
    Ok(roster) if roster.group == group -> {
      let heard =
        to_members(
          state:,
          members: others_than(roster, from),
          delivery: Heard(group:, from:, spoken:),
        )
      #(state, list.append(answer(True), heard))
    }
    _ -> #(state, answer(False))
  }
}

fn refuse(
  state state: State,
  from from: Identity,
  group group: GroupId,
  member member: Identity,
  result result: GroupActionResult,
) -> Done {
  let delivery = ActionResult(group:, member:, result:)
  #(state, send(state:, to: from, delivery:))
}

fn cancel_group_requests(state: State, group: GroupId) -> Done {
  cancel_requests(state, fn(request) { request.group == group })
}

// ---- the members' values ----

/// A member's report: taken at once, so its connection sends the next, and held and marked if
/// the character is in a group. One from another place marks the whole group: the client gives a
/// marker its place only as a 0x469 arrives, and only when its own zone is of the member's zone
/// family then (0x140426bc0), so the reporter needs the others' again.
fn reported(
  state state: State,
  from from: Identity,
  request request: Int,
  values values: MemberValues,
) -> Done {
  let taken = send(state:, to: from, delivery: ReportTaken(request:))
  case dict.get(state.member_of, from) {
    Error(Nil) -> #(state, taken)
    Ok(group) -> {
      let same_place = case dict.get(state.values, from) {
        Ok(last) -> place_of(last) == place_of(values)
        Error(Nil) -> False
      }
      let values = dict.insert(state.values, from, values)
      #(State(..state, values:), taken)
      |> then(fn(state) {
        case same_place {
          True -> mark(state, [from])
          False -> mark_group(state, group)
        }
      })
    }
  }
}

/// What of a member's values decides which others its client can place on its map.
fn place_of(values: MemberValues) -> #(Int, Int, Bool) {
  #(values.world_id, values.world_zone_id, values.terrain_loaded)
}

fn mark_group(state: State, group: GroupId) -> Done {
  case dict.get(state.groups, group) {
    Error(Nil) -> #(state, [])
    Ok(roster) -> mark(state, identities(roster.members))
  }
}

/// Marks each of `identities` whose values are held, and starts the news timer if something
/// is marked and none runs.
fn mark(state: State, identities: List(Identity)) -> Done {
  let marked =
    identities
    |> list.filter(dict.has_key(state.values, _))
    |> list.fold(state.marked, set.insert)
  let state = State(..state, marked:)
  case state.news_timer, set.is_empty(marked) {
    None, False -> {
      let #(state, number) = numbered(state)
      #(State(..state, news_timer: Some(number)), [
        start_timer(number:, after_ms: state.settings.news_ms),
      ])
    }
    _, _ -> #(state, [])
  }
}

fn forget_values(state state: State, identity identity: Identity) -> State {
  State(
    ..state,
    values: dict.delete(state.values, identity),
    marked: set.delete(state.marked, identity),
  )
}

/// Sends the news of every group with a marked member, and marks no one.
fn send_news(state: State) -> Done {
  let sent =
    state.marked
    |> set.to_list
    |> list.filter_map(dict.get(state.member_of, _))
    |> list.unique
    |> list.flat_map(group_news(state, _))
  #(State(..state, marked: set.new()), sent)
}

/// Each member in the world is sent the marked members of its group but itself, in one
/// delivery and in the roster's order.
fn group_news(state: State, group: GroupId) -> List(Out) {
  case dict.get(state.groups, group) {
    Error(Nil) -> []
    Ok(roster) -> {
      let changed = marked_values(state, roster)
      list.flat_map(roster.members, fn(member) {
        let to = member.card.identity
        case list.filter(changed, fn(one) { one.member != to }) {
          [] -> []
          members -> send(state:, to:, delivery: MemberNews(group:, members:))
        }
      })
    }
  }
}

/// The marked members of the roster with their values, in its order.
fn marked_values(state: State, roster: Roster) -> List(Changed) {
  list.filter_map(roster.members, fn(member) {
    let identity = member.card.identity
    use <- bool.guard(!set.contains(state.marked, identity), return: Error(Nil))
    result.map(dict.get(state.values, identity), Changed(identity, _))
  })
}

// ---- the group finder ----

/// What a character asks of the finder. A player the finder put in a match's party leaves the
/// party to leave the match; one that came with its party stays in it.
fn found(
  state state: State,
  card card: Card,
  ask ask: finder_rule.Ask(Identity),
  now now: Now,
) -> Done {
  let identity = card.identity
  let leaves_the_party =
    ask == finder_rule.LeaveMatch
    && finder_rule.held(state: state.finder, player: identity)
    == finder_rule.Matched(finder_rule.Added)
  case leaves_the_party, group_of(state:, identity:) {
    True, Ok(roster) -> leave(state:, from: identity, group: roster.group, now:)
    _, _ ->
      finding(state, finder_rule.ask(
        state: _,
        player: identity,
        card:,
        ask:,
        party: party_of(state:, identity:),
        online: dict.has_key(state.online, _),
        now:,
      ))
  }
}

/// The character's group as the finder judges it, with who of it is in the world.
fn party_of(
  state state: State,
  identity identity: Identity,
) -> Option(finder_rule.Party(Identity, Card)) {
  case group_of(state:, identity:) {
    Error(Nil) -> None
    Ok(roster) ->
      Some(finder_rule.Party(
        leader: roster.leader,
        members: list.map(roster.members, fn(member) {
          finder_rule.Member(
            id: member.card.identity,
            card: member.card,
            online: dict.has_key(state.online, member.card.identity),
          )
        }),
      ))
  }
}

/// Runs the finder on its state, its timers numbered from the service's count.
fn finding(
  state: State,
  decide: fn(finder_rule.State(Identity, Card)) ->
    #(
      finder_rule.State(Identity, Card),
      List(finder_rule.Effect(Identity, Card)),
    ),
) -> Done {
  finder_decided(
    state,
    decide(finder_rule.numbering(state.finder, state.next_number)),
  )
}

/// Keeps the finder's new state and carries out what it decided.
fn finder_decided(
  state: State,
  decided: #(
    finder_rule.State(Identity, Card),
    List(finder_rule.Effect(Identity, Card)),
  ),
) -> Done {
  let #(finder, effects) = decided
  let state =
    State(..state, finder:, next_number: finder_rule.next_number(finder))
  list.fold(effects, #(state, []), fn(done, effect) {
    use state <- then(done)
    case effect {
      finder_rule.Tell(to:, notice:) -> #(
        state,
        send(state:, to:, delivery: Finder(notice:)),
      )
      finder_rule.StartTimer(number:, after_ms:) -> #(state, [
        start_timer(number:, after_ms:),
      ])
      finder_rule.CancelTimer(number:) -> #(state, [cancel_timer(number)])
      finder_rule.Form(party:, others:) -> formed(state, party, others)
      finder_rule.Removes(player:, reason:) -> put_out(state:, player:, reason:)
      finder_rule.Ignored(why:) -> #(state, [
        log(LogInfo, "the groups service ignored " <> why),
      ])
    }
  })
}

/// A player a passed vote put out of its match, taken out of the party it is in. The finder
/// is told it has none, also when it was in no party.
fn put_out(
  state state: State,
  player player: Identity,
  reason reason: GroupRemoveReason,
) -> Done {
  case group_of(state:, identity: player) {
    Ok(roster) -> remove_member(state:, roster:, identity: player, reason:)
    Error(Nil) -> finding(state, finder_rule.parted(_, player))
  }
}

// ---- the state ----

fn group_of(
  state state: State,
  identity identity: Identity,
) -> Result(Roster, Nil) {
  use group <- result.try(dict.get(state.member_of, identity))
  dict.get(state.groups, group)
}

fn put_group(state state: State, roster roster: Roster) -> State {
  State(..state, groups: dict.insert(state.groups, roster.group, roster))
}

/// The id of the last group made: the start's number in the high 40 bits, the groups made since in
/// the low 24. So no id is used again after a restart of the service, and a late line or copy
/// never reaches another group. The start's number begins again with the node, and a saved place
/// holds a copy's number longer than that, so a saved copy is told from a later group's by the
/// time it was made new (`genesis_prime/map/dungeon_copy` `in_use`). A clock would not do for the
/// start: the system time of Erlang 29 may step back (`multi_time_warp`).
fn group_id(state: State) -> GroupId {
  GroupId(state.settings.start * groups_a_start + state.groups_made)
}

fn numbered(state: State) -> #(State, Int) {
  #(State(..state, next_number: state.next_number + 1), state.next_number)
}

fn full(roster: Roster) -> Bool {
  list.length(roster.members) >= roster.max_size
}

fn is_member(roster: Roster, identity: Identity) -> Bool {
  list.any(roster.members, fn(member) { member.card.identity == identity })
}

/// Every member of the roster but `identity`, in the roster's order.
fn others_than(roster: Roster, identity: Identity) -> List(Member) {
  list.filter(roster.members, fn(member) { member.card.identity != identity })
}

/// The member's place in the roster, which is its place in the list the message carries.
fn index_of(roster: Roster, identity: Identity) -> Int {
  list.length(
    list.take_while(roster.members, fn(member) {
      member.card.identity != identity
    }),
  )
}

fn flags_of(roster: Roster, identity: Identity) -> Flags {
  case
    list.find(roster.members, fn(member) { member.card.identity == identity })
  {
    Ok(member) -> member.flags
    Error(Nil) -> 0
  }
}

fn with_flags(
  roster: Roster,
  identity: Identity,
  change: fn(Flags) -> Flags,
) -> Roster {
  with_member(roster, identity, fn(member) {
    Member(..member, flags: change(member.flags))
  })
}

fn with_member(
  roster: Roster,
  identity: Identity,
  change: fn(Member) -> Member,
) -> Roster {
  let members =
    list.map(roster.members, fn(member) {
      case member.card.identity == identity {
        True -> change(member)
        False -> member
      }
    })
  Roster(..roster, members:)
}

fn has(flags: Flags, bit: Flags) -> Bool {
  int.bitwise_and(flags, bit) != 0
}

fn flags_change(
  roster roster: Roster,
  identity identity: Identity,
  from_promotion from_promotion: Bool,
) -> Delivery {
  FlagsChanged(
    group: roster.group,
    member: identity,
    member_index: index_of(roster, identity),
    flags: flags_of(roster, identity),
    from_promotion:,
  )
}

// ---- effects ----

/// The delivery for the character, on the connection it is on; nothing for one not in the
/// world.
fn send(
  state state: State,
  to to: Identity,
  delivery delivery: Delivery,
) -> List(Out) {
  case dict.get(state.online, to) {
    Ok(Presence(connection:, ..)) -> [
      OwnEffect(step.Send(
        to: Connection(connection),
        message: Addressed(to:, delivery:),
      )),
    ]
    Error(Nil) -> []
  }
}

fn to_members(
  state state: State,
  members members: List(Member),
  delivery delivery: Delivery,
) -> List(Out) {
  list.flat_map(members, fn(member) {
    send(state:, to: member.card.identity, delivery:)
  })
}

fn start_timer(number number: Int, after_ms after_ms: Int) -> Out {
  OwnEffect(StartServiceTimer(timer: TimerId(number), after_ms:))
}

fn cancel_timer(number: Int) -> Out {
  OwnEffect(CancelServiceTimer(TimerId(number)))
}

fn log(level: LogLevel, text: String) -> Out {
  Log(LogLine(level:, text:, about: step.no_one))
}
