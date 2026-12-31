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
//// A map change and a map crash keep all of it but the way back out of a match's copy, which
//// an arrival elsewhere forgets; a camp clears it.
////
//// ```
//// party line ──▶ the limit ──▶ Said(group, request) ──▶ groups ── SayAnswered ──▶ 0x1c2 or 0x1d3
//// ```
////
//// - A party line is held here, not in the chat, which a map change makes anew. It is dropped
////   when the service answers it, when the service is lost (0x1d3 NotInGroup) and at a camp,
////   which answers nothing: the members may have the line, and the client frees a line no
////   answer reaches after 30 s and shows nothing (`0x140405cb0`).
//// - A line is told at once, so it keeps its order against a later leave. What the service
////   sends back is written as the member frames are, in the order it arrives.
//// - An invite or a join request goes to the named player's connection first, which holds the
////   ignore list, through a watch on the name (`group_tell`). A watch that ends shows that no
////   player holds the name (0x41d or 0x456, PlayerNotFound).
//// - The client shows one invite; its 0x41a answers it and 0x453's last bit is 1 for a join
////   request, 0 for a referral, which the server never sends (`opcode.0x453`).
//// - A delivery for a character the connection no longer plays is dropped. A tell for one, or
////   to a connection that does not watch the service, is answered NotDelivered.
//// - A lost service also expires the join request the player waits on and the one shown.
////
//// ```
//// in the copy of the group g, not in g ──▶ 0x689, a timer of 30 s ──▶ the timer, or 0x57c
//// ──▶ MovesOut
//// back in g, or a move out of the copy ──▶ 0x688, the timer is void
//// ```
////
//// - Who may stay in a built dungeon's copy (`residence_map.stand`) is judged at the first
////   answer to `Present` of an entry into a group's copy, at `Joined` and at `Left`: the
////   countdown runs in another group's copy, and in a group's copy with no group. The player's
////   own copy never counts it out. Only that entry asks the service to answer a character in
////   no group.
//// - A restart of the groups service counts nobody out (a marked guess): the end of its watch
////   and its answers to the watch after do not judge, except a `Joined`.
//// - An arrival in the same copy again, after a map change or a map crash, starts the countdown
////   again: the client closes the window at every world change (`0x1403b6de0.resets`) and
////   counts 30 seconds from each 0x689, so the player always sees the time it has. A camp drops
////   it.
//// - A player on its way out of its match's copy is not counted out, and is judged when it
////   arrives there again: a unit that is leaving for a place in the same copy, as a respawn
////   does, drops the move out.
////
//// ```
//// unit ── MemberReport ──▶ Report(request) ──▶ groups ── ReportTaken(request) ──▶ the next
//// groups ── MemberNews ──▶ one 0x466 a member, then one 0x469 a world
//// ```
////
//// - One report is out at a time and only the newest one given since waits for it, so a slow
////   service holds at most one report of each connection. A report with no group, or with the
////   service not watched, is dropped, and a lost service drops the one that waits.
//// - The client writes a 0x466 into the member it holds, and crashes for one it does not hold
////   (`0x140607490`): news of another group than the one shown is dropped, and the service
////   sends a member's removal before any later news.

import genesis_prime/character/character_name
import genesis_prime/character/chat/chat
import genesis_prime/character/group/finder
import genesis_prime/character/residence/residence_map
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_channel_result.{NotInGroup, Throttled}
import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/message/float32
import genesis_prime/data/message/group_action_result.{type GroupActionResult}
import genesis_prime/data/message/group_add.{GroupAdd}
import genesis_prime/data/message/group_identity.{GroupIdentity}
import genesis_prime/data/message/group_info.{GroupInfo}
import genesis_prime/data/message/group_invite.{type GroupInvite}
import genesis_prime/data/message/group_invite_response.{
  type GroupInviteResponse,
}
import genesis_prime/data/message/group_invite_result.{GroupInviteResult}
import genesis_prime/data/message/group_invited.{GroupInvited}
import genesis_prime/data/message/group_join.{GroupJoin}
import genesis_prime/data/message/group_join_request.{GroupJoinRequest}
import genesis_prime/data/message/group_kick.{type GroupKick}
import genesis_prime/data/message/group_leave.{type GroupLeave}
import genesis_prime/data/message/group_left.{GroupLeft}
import genesis_prime/data/message/group_member.{type GroupMember, GroupMember}
import genesis_prime/data/message/group_member_flags_changed.{
  GroupMemberFlagsChanged,
}
import genesis_prime/data/message/group_member_place.{GroupMemberPlace}
import genesis_prime/data/message/group_member_positions.{GroupMemberPositions}
import genesis_prime/data/message/group_member_promoted.{GroupMemberPromoted}
import genesis_prime/data/message/group_member_stats.{GroupMemberStats}
import genesis_prime/data/message/group_operation_result.{GroupOperationResult}
import genesis_prime/data/message/group_place.{GroupPlace}
import genesis_prime/data/message/group_position.{GroupPosition}
import genesis_prime/data/message/group_promote.{type GroupPromote}
import genesis_prime/data/message/group_remove.{GroupRemove}
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/group_request_answer.{type GroupRequestAnswer}
import genesis_prime/data/message/group_request_join.{type GroupRequestJoin}
import genesis_prime/data/message/group_request_result.{GroupRequestResult}
import genesis_prime/data/message/group_result.{type GroupResult}
import genesis_prime/data/message/group_stat.{GroupStat}
import genesis_prime/data/message/half_float
import genesis_prime/data/message/pending_removal_cancel.{PendingRemovalCancel}
import genesis_prime/data/message/pending_removal_start.{PendingRemovalStart}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/client_connection.{type Allowance}
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule.{
  type Addressed, type Card, type Command, type GroupId, type Identity,
  type InviteId, type MemberValues,
}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type EndKind, type LogLevel, type WatchId, LogInfo,
  LogWarning, WatchId,
}
import genesis_prime/shared/group/group_tell
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The number of the first watch a character's group feature opens: above the chat's and below
/// the friend invites'.
const first_watch = 500_000_000

/// How long after the service is lost the connection watches it again, a guess the server makes.
const retry_ms = 5000

/// How long a player that may not stay in its copy has before it is moved out
/// (`GameFormula 1123`).
const removal_ms = 30_000

/// The reason of the removal window (0x689): 0, the player left the group (`opcode.0x689`),
/// whose other three reasons are about a community. Sending it for every count-out, a kick, a
/// break-up and a login into another group's copy too, is a marked guess.
const removal_reason = 0

/// The group flags of an ordinary party: bit 0 set, bit 1 (a raid) clear (`GroupFlags.bits`),
/// and bit 3, without which the client's Vote to kick sends nothing (`GroupFlags.kick_vote`).
const party_flags = 9

/// The flag of 0x469 for a member in PvE combat: bit 1 (`0x140426bc0`).
const pve_combat_flag = 2

/// A phase word of 0x466 with bit 0 alone.
const first_phase = 1

/// A stat entry of a member record or of 0x466, sent as 0 as its meaning is open.
pub const no_stat = GroupStat(value_16: 0, value_8: 0)

/// A character's party lines before the groups service hears them: ten at once, then one a
/// second, a guess the server makes, so that one player cannot fill the one service's mailbox.
/// It is also the most lines that wait for the service's answer, which bounds the mailbox when
/// the service is slow.
const line_burst = 10

const lines_a_second = 1

/// The bits of 0x41a's roles word the client writes (0x140742c60).
const roles_limit = 8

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

/// The character's report to the groups service: none out, or the one numbered `request` out
/// on `connection`, with the newest values given since, which go when it is taken.
pub type Reporting {
  Idle
  Awaiting(connection: ConnectionId, request: Int, newest: Option(MemberValues))
}

/// The countdown after which the player is moved out of the dungeon copy it stands in: the
/// copy and its number.
pub type Removal {
  Removal(copy: MapId, number: Int)
}

/// The group the client shows, the invite it shows, the watch on the service, the tells to
/// other connections, the number of the next watch, party line or report, the member whose
/// group the player waits to join, the requester whose join request the client shows, the party
/// lines not yet answered by their numbers, what is left of the limit on them, from the first
/// line on, and the report out to the service.
pub type State {
  State(
    service: ServiceWatch,
    membership: Option(Membership),
    invite: Option(OpenInvite),
    told: List(PeerTell),
    next_watch: Int,
    asked_to_join: Option(String),
    request_shown: Option(String),
    lines: Dict(Int, chat.PartyLine),
    allowance: Option(Allowance),
    reporting: Reporting,
    /// The map the player stands in, `None` before its first arrival and once it leaves a copy.
    stands: Option(MapId),
    /// What the map of `stands` is to the groups, told with it, so that judging it reads no
    /// tables: `NoDungeonCopy` with none.
    stand: residence_map.Stand,
    /// The countdown that runs, `None` with none.
    removal: Option(Removal),
    /// The countdowns begun, the last one's number.
    removals: Int,
    /// The copy in which no countdown began because a move out was ordered, `None` with none:
    /// an arrival there shows that the move was lost.
    moving_out: Option(MapId),
    /// Whether the first answer to the `Present` of an entry into a group's copy is still
    /// awaited: it judges whether the player may stay, also when it is in no group.
    awaiting_entry: Bool,
    /// The player's place in the group finder.
    finder: finder.State,
    /// Where the player comes out of its match's copy, `None` for the dungeon's entrance.
    /// A map change keeps it, and an arrival anywhere but that copy forgets it.
    way_back: Option(WayBack),
  )
}

/// The group the player is in: its leader and its characters, this one among them, and the
/// faction of each.
pub type Membership {
  Membership(
    group: GroupId,
    leader: Identity,
    members: List(Identity),
    factions: Dict(Identity, Int),
  )
}

/// The place a player stood at when its match moved it into the copy `copy`.
pub type WayBack {
  WayBack(copy: MapId, place: Place)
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
  /// Start the countdown's timer, which tells the character the countdown numbered `number` ran
  /// out.
  StartsRemoval(number: Int, after_ms: Int)
  CancelsRemoval(number: Int)
}

/// What one step of the feature decided, in order.
pub type Effect {
  Log(level: LogLevel, text: String)
  Send(frame: Frame)
  Shell(effect: ShellEffect)
  /// Party chat for the client, which the chat writes as frames (`chat.party_frame`).
  Chats(news: chat.PartyNews)
  /// The player's group changed, 0 for none: the unit is copied it.
  CopiesToUnit(group_id: Int)
  /// The countdown ran out or the player asked to go now: the unit moves the player outside.
  MovesOut
  /// The player is moved into the copy `copy` of its match, as `entering` says.
  Enters(copy: MapId, entering: finder.Entering)
}

/// A character that has not entered the world: no group, no invite, nothing watched.
pub fn new() -> State {
  State(
    service: Unwatched,
    membership: None,
    invite: None,
    told: [],
    next_watch: first_watch,
    asked_to_join: None,
    request_shown: None,
    lines: dict.new(),
    allowance: None,
    reporting: Idle,
    stands: None,
    stand: residence_map.NoDungeonCopy,
    removal: None,
    removals: 0,
    moving_out: None,
    awaiting_entry: False,
    finder: finder.new(),
    way_back: None,
  )
}

/// `new`, numbering its watches from `next_watch`: a character entering on a connection that
/// has watched before.
pub fn starting(next_watch next_watch: Int) -> State {
  State(..new(), next_watch:)
}

/// The character of `card` entered the world in `map`, which is `stand` to the groups, or
/// arrived in it after a map change: the service is watched and told, unless it was told
/// before; an entry into a group's copy awaits its answer. An arrival in another map than the
/// countdown's copy ends the countdown, one in that copy starts it again, one in a copy the
/// player was to be moved out of is judged, and a player in a group is sent the record of its
/// own place.
pub fn entered(
  group group: State,
  connection connection: ConnectionId,
  card card: Card,
  map map: MapId,
  stand stand: residence_map.Stand,
) -> #(State, List(Effect)) {
  let way_back = option.from_result(way_back_from(group:, map:))
  let stands = State(..group, stands: Some(map), stand:, way_back:)
  case group.service {
    Unwatched -> {
      let awaiting_entry = case stand {
        residence_map.GroupCopy(..) -> True
        residence_map.OwnCopy | residence_map.NoDungeonCopy -> False
      }
      present(group: State(..stands, awaiting_entry:), connection:, card:)
    }
    Up(..) | Down(..) -> {
      // The finder hears of the arrival first: the player is no longer on its way out.
      let #(found, arrived) = finder.arrived(state: stands.finder, map:)
      let stands = State(..stands, finder: found, moving_out: None)
      let #(stands, countdown) = case stands.removal {
        Some(removal) if removal.copy != map -> countdown_ended(group: stands)
        // A fresh 30 seconds on each arrival is the server's guess: the client closed the
        // window at the world change and counts 30 seconds from each 0x689.
        Some(removal) -> {
          let #(stands, begun) = countdown_began(group: stands, map:)
          #(stands, [Shell(CancelsRemoval(number: removal.number)), ..begun])
        }
        None if group.moving_out == Some(map) -> judged(group: stands)
        None -> #(stands, [])
      }
      #(
        stands,
        list.flatten([countdown, own_place(stands), finder_said(arrived)]),
      )
    }
  }
}

/// The way back held for the match's copy `map`, `Error(Nil)` for any other map.
pub fn way_back_from(
  group group: State,
  map map: MapId,
) -> Result(WayBack, Nil) {
  case group.way_back {
    Some(back) if back.copy == map -> Ok(back)
    Some(_) | None -> Error(Nil)
  }
}

/// The player leaves the copy it stands in: the countdown, if one runs, is void.
pub fn departs(group group: State) -> #(State, List(Effect)) {
  countdown_ended(
    group: State(..group, stands: None, stand: residence_map.NoDungeonCopy),
  )
}

/// Sync to Group: the player leaves the copy it stands in for the group's copy `copy`, which
/// is `stand` to the groups and which the join after the leave takes it into.
pub fn syncs(
  group group: State,
  copy copy: MapId,
  stand stand: residence_map.Stand,
) -> #(State, List(Effect)) {
  let #(group, effects) = departs(group:)
  #(State(..group, stands: Some(copy), stand:), effects)
}

/// The timer of the countdown numbered `number` ran out: the player is moved out, unless that
/// countdown is over.
pub fn removal_due(
  group group: State,
  number number: Int,
) -> #(State, List(Effect)) {
  case group.removal {
    Some(removal) if removal.number == number -> #(group, [MovesOut])
    Some(_) | None -> #(group, [])
  }
}

/// 0x57c: the player asks to be removed now, which the client sends only while the countdown
/// runs.
pub fn leave_asked(group group: State) -> #(State, List(Effect)) {
  case group.removal {
    Some(_) -> #(group, [MovesOut])
    None -> #(group, [
      Log(LogWarning, "a request to be removed with no countdown running"),
    ])
  }
}

/// The client asked something of the group finder; `card` gives the character's card as it is
/// now, from its realm's number.
pub fn finder_asked(
  group group: State,
  connection connection: ConnectionId,
  card card: fn(Int) -> Card,
  player player: finder.Player,
  asked asked: FinderAsked,
) -> #(State, List(Effect)) {
  let up = case group.service {
    Up(..) -> True
    Down(..) | Unwatched -> False
  }
  let #(state, ask, effects) =
    finder.asked(state: group.finder, player:, up:, asked:)
  // The service is asked first: a player leaving its match is moved out after.
  let told = asked_of_finder(group:, connection:, card:, ask:)
  #(State(..group, finder: state), list.append(told, finder_said(effects)))
}

/// The dungeon's event of the map the player stands in has ended.
pub fn dungeon_ended(
  group group: State,
  connection connection: ConnectionId,
  card card: fn(Int) -> Card,
) -> #(State, List(Effect)) {
  let ask = finder.dungeon_ended(group.finder, stands: group.stands)
  #(group, asked_of_finder(group:, connection:, card:, ask:))
}

/// The player is owed the move into its match's copy, or none (`finder.owes`).
pub fn owes_move(
  group group: State,
  copy copy: MapId,
  owed owed: Option(finder.Entering),
) -> State {
  State(..group, finder: finder.owes(group.finder, copy:, owed:))
}

/// The move owed into its match's copy (`finder.owed`).
pub fn owed_move(
  group group: State,
  copy copy: MapId,
) -> Option(finder.Entering) {
  finder.owed(group.finder, copy:)
}

/// The player can be moved again after a pause: a move still owed is made.
pub fn resumed(group group: State) -> #(State, List(Effect)) {
  #(group, finder_said(finder.resumed(group.finder)))
}

/// The character the service was told of, `None` before the character entered the world.
pub fn me(group group: State) -> Option(Identity) {
  case group.service {
    Up(me:, ..) | Down(me:) -> Some(me)
    Unwatched -> None
  }
}

/// Whether the player may reset its owner's copy: alone, or the group's leader.
pub fn leads(group group: State) -> Bool {
  case group.membership {
    None -> True
    Some(membership) -> Some(membership.leader) == me(group:)
  }
}

/// The characters of the player's group, this one among them, none with no group.
pub fn members(group group: State) -> List(Identity) {
  case group.membership {
    Some(membership) -> membership.members
    None -> []
  }
}

/// Whether the player's group holds characters of both factions.
pub fn crosses_factions(group group: State) -> Bool {
  case group.membership {
    Some(membership) ->
      list.length(list.unique(dict.values(membership.factions))) > 1
    None -> False
  }
}

/// The group the player is in.
fn own_group(group: State) -> Option(GroupId) {
  option.map(group.membership, fn(membership) { membership.group })
}

fn countdown_ended(group group: State) -> #(State, List(Effect)) {
  case group.removal {
    Some(removal) -> #(State(..group, removal: None), [
      sent(
        pending_removal_cancel.message_id,
        PendingRemovalCancel,
        pending_removal_cancel.encode,
      ),
      Shell(CancelsRemoval(number: removal.number)),
    ])
    None -> #(group, [])
  }
}

/// Whether the player may stay where it stands: the countdown begins in the copy of a group it
/// is not in, goes on if it already runs for that copy, and ends anywhere it may stay. Between
/// two maps nothing is judged.
fn judged(group group: State) -> #(State, List(Effect)) {
  use map <- unless_between_maps(group)
  case group.stand {
    residence_map.GroupCopy(group_id:) ->
      case group_id == held_id(group:), group.removal {
        True, _ -> countdown_ended(group:)
        False, Some(removal) if removal.copy == map -> #(group, [])
        False, _ ->
          case finder.is_leaving(group.finder, map:) {
            True -> #(State(..group, moving_out: Some(map)), [])
            False -> countdown_began(group:, map:)
          }
      }
    residence_map.OwnCopy | residence_map.NoDungeonCopy ->
      countdown_ended(group:)
  }
}

fn unless_between_maps(
  group: State,
  then: fn(MapId) -> #(State, List(Effect)),
) -> #(State, List(Effect)) {
  case group.stands {
    Some(map) -> then(map)
    None -> #(group, [])
  }
}

fn countdown_began(
  group group: State,
  map map: MapId,
) -> #(State, List(Effect)) {
  let number = group.removals + 1
  let removal = Removal(copy: map, number:)
  #(State(..group, removal: Some(removal), removals: number), [
    sent(
      pending_removal_start.message_id,
      PendingRemovalStart(reason: removal_reason),
      pending_removal_start.encode,
    ),
    Shell(StartsRemoval(number:, after_ms: removal_ms)),
  ])
}

/// The record of the player's own place (0x467) of a player in a group, which the client's
/// Sync to Group button shows by: it is out of the group's instance only in a dungeon copy that
/// is not the group's.
fn own_place(group: State) -> List(Effect) {
  case own_group(group), group.service, group.stands {
    Some(groups_rule.GroupId(group_id)), Up(me:, ..), Some(map) -> {
      let in_instance = case group.stand {
        residence_map.OwnCopy -> 0
        residence_map.GroupCopy(group_id: held) if held != group_id -> 0
        residence_map.GroupCopy(..) | residence_map.NoDungeonCopy -> 1
      }
      [
        sent(
          group_member_place.message_id,
          GroupMemberPlace(
            group_id:,
            realm_id: me.realm_id,
            character_id: me.character_id,
            place: GroupPlace(
              realm_id: me.realm_id,
              world_id: map.world_id,
              map_id: 0,
              phase_id: 0,
            ),
            in_instance:,
          ),
          group_member_place.encode,
        ),
      ]
    }
    None, _, _
    | Some(_), Down(..), _
    | Some(_), Unwatched, _
    | Some(_), Up(..), None
    -> []
  }
}

/// The character left the world for character select: the service is told, and every watch and
/// the retry end. A tell's watch number is not taken again, so no late reply names a new tell.
/// The service watch's number is, when no tell came after it.
pub fn left(
  group group: State,
  connection connection: ConnectionId,
) -> #(State, List(Effect)) {
  let service = case group.service {
    Up(watch:, me:) -> [
      tell_groups(watch:, connection:, command: groups_rule.Absent(me)),
      Shell(Unwatch(watch:)),
    ]
    Down(..) -> [Shell(CancelsRetry)]
    Unwatched -> []
  }
  let told = list.map(group.told, fn(peer) { Shell(Unwatch(peer.watch)) })
  let next_watch = case group.service {
    Up(watch: WatchId(number), ..) if number + 1 == group.next_watch -> number
    Up(..) | Down(..) | Unwatched -> group.next_watch
  }
  let timers = case group.removal {
    Some(removal) -> [Shell(CancelsRemoval(number: removal.number))]
    None -> []
  }
  #(starting(next_watch:), list.flatten([service, told, timers]))
}

/// The client asked something of its group.
pub fn asked(
  group group: State,
  player player: Player,
  asked asked: Asked,
) -> #(State, List(Effect)) {
  case asked {
    Invites(invite:) ->
      ask_by_name(
        group:,
        player:,
        name: invite.name,
        realm_name: invite.realm_name,
        asking: Inviting,
      )
    AsksToJoin(request:) ->
      ask_by_name(
        group:,
        player:,
        name: request.name,
        realm_name: request.realm_name,
        asking: AskingToJoin,
      )
    AnswersInvite(response:) -> answer_invite(group:, player:, response:)
    Leaves(leave:) -> {
      let id = groups_rule.GroupId(leave.group_id)
      to_service(group:, player:, command: fn(me) {
        case leave.disband {
          0 -> groups_rule.Leave(from: me, group: id)
          _ -> groups_rule.Disband(from: me, group: id)
        }
      })
    }
    Kicks(kick:) ->
      to_service(group:, player:, command: fn(me) {
        groups_rule.Kick(
          from: me,
          group: groups_rule.GroupId(kick.group_id),
          member: groups_rule.Identity(
            realm_id: kick.realm_id,
            character_id: kick.character_id,
          ),
        )
      })
    Promotes(promote:) ->
      to_service(group:, player:, command: fn(me) {
        groups_rule.Promote(
          from: me,
          group: groups_rule.GroupId(promote.group_id),
          member: groups_rule.Identity(
            realm_id: promote.realm_id,
            character_id: promote.character_id,
          ),
        )
      })
    AnswersRequest(answer:) ->
      case answer.answers_request {
        0 -> #(group, [
          Log(
            LogWarning,
            "an answer to a member's referral, which the server never sends",
          ),
        ])
        _ -> {
          let group = State(..group, request_shown: None)
          to_service(group:, player:, command: fn(me) {
            groups_rule.Reply(
              from: me,
              token: groups_rule.Token(answer.request_token),
              accept: answer.accepted == 1,
            )
          })
        }
      }
  }
}

/// Another player's connection told this one of an invite or a join request, or that one of
/// this connection's was not delivered.
pub fn told(
  group group: State,
  player player: Player,
  tell tell: group_tell.Tell,
) -> #(State, List(Effect)) {
  case tell {
    group_tell.Invite(from:, watch:, invitee:, inviter:) ->
      offered(
        group:,
        player:,
        from:,
        watch:,
        named: invitee,
        sender: inviter,
        command: fn(to) { groups_rule.Offer(from: inviter, to:) },
      )
    group_tell.JoinRequest(from:, watch:, member:, requester:) ->
      offered(
        group:,
        player:,
        from:,
        watch:,
        named: member,
        sender: requester,
        command: fn(member) { groups_rule.Request(requester:, member:) },
      )
    group_tell.NotDelivered(watch:, sender:) ->
      case sender == player.card.identity {
        False -> #(group, [])
        True ->
          case peer_gone(group:, watch: WatchId(watch)) {
            Ok(#(group, peer)) -> #(group, [
              Shell(Unwatch(peer.watch)),
              not_found(peer:),
            ])
            Error(Nil) -> #(group, [])
          }
      }
  }
}

/// The player said `line` on party chat at the monotonic time `now_ms`: it is told to the
/// service for the group the client is in now, or refused.
pub fn says(
  group group: State,
  connection connection: ConnectionId,
  now_ms now_ms: Int,
  line line: chat.PartyLine,
) -> #(State, List(Effect)) {
  case own_group(group), group.service {
    Some(id), Up(watch:, me:) -> {
      let throttled = #(group, [refused_line(line:, result: Throttled)])
      case
        client_connection.spend_fixed(
          left: group.allowance,
          burst: line_burst,
          per_second: lines_a_second,
          now_ms:,
        )
      {
        Ok(allowance) -> {
          use <- bool.guard(
            when: dict.size(group.lines) >= line_burst,
            return: throttled,
          )
          let #(WatchId(request), group) = numbered(group:)
          let lines = dict.insert(group.lines, request, line)
          let said =
            groups_rule.Said(from: me, group: id, request:, spoken: line.spoken)
          #(State(..group, lines:, allowance: Some(allowance)), [
            tell_groups(watch:, connection:, command: said),
          ])
        }
        Error(Nil) -> throttled
      }
    }
    None, _ | Some(_), Down(..) | Some(_), Unwatched -> #(group, [
      refused_line(line:, result: NotInGroup),
    ])
  }
}

/// The unit gave the character's values: told to the service now, or held while a report is
/// out.
pub fn reported(
  group group: State,
  connection connection: ConnectionId,
  values values: MemberValues,
) -> #(State, List(Effect)) {
  case own_group(group), group.service, group.reporting {
    Some(_), Up(watch:, me:), Idle -> {
      let #(WatchId(request), group) = numbered(group:)
      let reporting = Awaiting(connection:, request:, newest: None)
      let report = groups_rule.Report(from: me, request:, values:)
      #(State(..group, reporting:), [
        tell_groups(watch:, connection:, command: report),
      ])
    }
    Some(_), Up(..), Awaiting(connection:, request:, ..) -> {
      let reporting = Awaiting(connection:, request:, newest: Some(values))
      #(State(..group, reporting:), [])
    }
    None, _, _ | Some(_), Down(..), _ | Some(_), Unwatched, _ -> #(group, [])
  }
}

/// The service took the report `request`: the values held since go next.
fn report_taken(
  group group: State,
  request request: Int,
) -> #(State, List(Effect)) {
  case group.reporting {
    Awaiting(connection:, request: out, newest:) if out == request -> {
      let group = State(..group, reporting: Idle)
      case newest {
        Some(values) -> reported(group:, connection:, values:)
        None -> #(group, [])
      }
    }
    Awaiting(..) | Idle -> #(group, [])
  }
}

fn refused_line(
  line line: chat.PartyLine,
  result result: chat_channel_result.ChatChannelResult,
) -> Effect {
  Chats(chat.PartyRefused(line:, result:))
}

/// The id of the group the client shows, 0 for none: what a unit is started with.
pub fn held_id(group group: State) -> Int {
  case own_group(group) {
    Some(groups_rule.GroupId(number)) -> number
    None -> 0
  }
}

/// The groups service sent a delivery: written for the character the service was told of, and
/// dropped for any other.
pub fn delivered(
  group group: State,
  connection connection: ConnectionId,
  card card: fn(Int) -> Card,
  addressed addressed: Addressed,
  may_play may_play: fn(Int) -> Bool,
  world_of world_of: fn(Int) -> Result(Int, Nil),
) -> #(State, List(Effect)) {
  case group.service {
    Up(me:, ..) if me == addressed.to ->
      delivery_judged(
        group:,
        connection:,
        card:,
        me:,
        delivery: addressed.delivery,
        may_play:,
        world_of:,
      )
    Up(..) | Down(..) | Unwatched -> #(group, [])
  }
}

/// A watch ended; `Error(Nil)` when it is none of the feature's.
pub fn watch_ended(
  group group: State,
  watch watch: WatchId,
  end end: EndKind,
) -> Result(#(State, List(Effect)), Nil) {
  case group.service {
    Up(watch: service, me:) if service == watch ->
      case end {
        step.Stopped -> Ok(#(group, []))
        step.Crashed -> Ok(service_lost(group:, me:))
      }
    Up(..) | Down(..) | Unwatched -> {
      use #(group, peer) <- result.map(peer_gone(group:, watch:))
      #(group, [not_found(peer:)])
    }
  }
}

/// The retry timer fired: `card` gives the character's card as it is now, from its realm's
/// number.
pub fn retry_due(
  group group: State,
  connection connection: ConnectionId,
  card card: fn(Int) -> Card,
) -> #(State, List(Effect)) {
  case group.service {
    Down(me:) -> present(group:, connection:, card: card(me.realm_id))
    Up(..) | Unwatched -> #(group, [])
  }
}

/// The server's gaps in what a connection writes of groups, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Groups",
      missing: "A member's record (0x041F, 0x0424, 0x0427, 0x0405) sends 0 for the twelve 16-bit fields, the stat entries, the mentoring identity, the group finder mask and the place's zone, map and phase: which values the client's member frames need is open.",
    ),
    gap.Entry(
      area: "Groups",
      missing: "A group's loot rule, threshold rule, threshold quality, harvest rule and markers (0x0427) are sent as 0 and none: the loot mode numbers are not read, and no marker is set.",
    ),
    gap.Entry(
      area: "Groups",
      missing: "The values the client's handlers never read (the 64-bit value of 0x041D and 0x0456, the 32-bit value of 0x0405, 0x0447 and 0x0450) are sent as 0.",
    ),
    gap.Entry(
      area: "Groups",
      missing: "A member's values (0x0466) send 0 for the group finder mask, the half float after it and the five stat entries, whose meanings are open, and for the healing absorb and its maximum, which no effect builds; the effective level is the level, as mentoring is not built. A member's place (0x0469) never has the PvP combat bit, as no PvP combat is built.",
    ),
    gap.Entry(
      area: "Groups",
      missing: "A member's values and place reach the others once a second at most, a guess the server makes, as the client states no rate. Ready checks, loot rules, markers, mentoring, roles, referrals (0x044F) and raids are not built.",
    ),
    gap.Entry(
      area: "Groups",
      missing: "A member who enters the world with a changed card value other than its level and path is shown so to itself: the other members are sent the level and path again with its values (0x0466) and keep the rest as they were last sent.",
    ),
    gap.Entry(
      area: "Groups",
      missing: "A character's party lines are limited to ten at once, ten unanswered and then one a second, and one more is refused as Throttled: the client states no rate, so the limit is a guess.",
    ),
    gap.Entry(
      area: "Groups",
      missing: "The record of a member's place and instance (0x0467) is sent to that member only: what the other members should be sent is open.",
    ),
    gap.Entry(
      area: "Groups",
      missing: "After the groups service crashes, a player in a group's dungeon copy stays in it and is not counted out, a guess: the next join of a group or the next login asks who may stay.",
    ),
    gap.Entry(
      area: "Groups",
      missing: "An invite or a join request is never refused for a PvP flag (PvPFlagRestriction) or for the other faction (WrongFaction): no rule of a group reads a player's flag or faction, and a group may hold both factions.",
    ),
  ]
}

/// The service is watched and told the character is here.
fn present(
  group group: State,
  connection connection: ConnectionId,
  card card: Card,
) -> #(State, List(Effect)) {
  let #(watch, group) = numbered(group:)
  #(State(..group, service: Up(watch:, me: card.identity)), [
    Shell(Watch(watch:, target: step.Groups)),
    tell_groups(
      watch:,
      connection:,
      command: groups_rule.Present(card:, awaits_answer: group.awaiting_entry),
    ),
  ])
}

/// Tells the service `command` through the watch on it.
fn tell_groups(
  watch watch: WatchId,
  connection connection: ConnectionId,
  command command: Command,
) -> Effect {
  Shell(TellGroups(watch:, message: groups_rule.Message(connection:, command:)))
}

fn numbered(group group: State) -> #(WatchId, State) {
  #(WatchId(group.next_watch), State(..group, next_watch: group.next_watch + 1))
}

/// The service crashed and every group with it: the client is out of its group, its invite
/// window closes, the join requests waiting expire and the service is watched again after
/// `retry_ms`.
fn service_lost(group group: State, me me: Identity) -> #(State, List(Effect)) {
  let out = case own_group(group) {
    Some(id) -> [
      left_frame(group: id, reason: group_remove_reason.RemovedByServer),
      CopiesToUnit(group_id: 0),
    ]
    None -> []
  }
  let closed = case group.invite {
    Some(OpenInvite(inviter:, ..)) -> [
      invite_result(name: inviter, result: group_result.ExpiredInvitee),
    ]
    None -> []
  }
  let expired =
    option.values([
      option.map(group.asked_to_join, fn(name) {
        request_result(name:, result: group_result.ExpiredInviter)
      }),
      option.map(group.request_shown, fn(name) {
        request_result(name:, result: group_result.ExpiredInvitee)
      }),
    ])
  let unsent =
    group.lines
    |> dict.to_list
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
    |> list.map(fn(held) { refused_line(line: held.1, result: NotInGroup) })
  let #(found, unfound) = finder.lost(group.finder)
  let group =
    State(
      ..group,
      finder: found,
      service: Down(me:),
      membership: None,
      awaiting_entry: False,
      invite: None,
      asked_to_join: None,
      request_shown: None,
      lines: dict.new(),
      reporting: Idle,
    )
  #(
    group,
    list.flatten([
      out,
      finder_said(unfound),
      closed,
      expired,
      unsent,
      [Shell(StartsRetry(after_ms: retry_ms))],
    ]),
  )
}

/// The client invites or asks to join by name: what it can be refused for here, else a watch on
/// the name and the tell through it.
fn ask_by_name(
  group group: State,
  player player: Player,
  name name: String,
  realm_name realm_name: String,
  asking asking: Asking,
) -> #(State, List(Effect)) {
  let folded = character_name.fold(name:)
  let elsewhere =
    realm_name != ""
    && character_name.fold(name: realm_name)
    != character_name.fold(name: player.realm_name)
  let refused = fn(result) { #(group, [refusal(asking:, name:, result:)]) }
  case name, group.service {
    "", _ -> #(group, [
      Log(LogWarning, "an invite or join request with no name"),
    ])
    _, _ if elsewhere -> refused(group_result.RealmNotFound)
    _, service -> {
      let own = character_name.fold(name: player.card.details.name)
      case folded == own, service {
        True, _ -> refused(group_result.NoInvitingSelf)
        False, Down(..) | False, Unwatched -> refused(group_result.Busy)
        False, Up(..) ->
          told_character(group:, player:, asking:, name:, folded:)
      }
    }
  }
}

/// Watches the character of the folded name and tells them what the player asks; `name` is as
/// the client typed it.
fn told_character(
  group group: State,
  player player: Player,
  asking asking: Asking,
  name name: String,
  folded folded: String,
) -> #(State, List(Effect)) {
  let #(watch, group) = numbered(group:)
  let WatchId(number) = watch
  let tell = case asking {
    Inviting ->
      group_tell.Invite(
        from: player.connection,
        watch: number,
        invitee: folded,
        inviter: player.card,
      )
    AskingToJoin ->
      group_tell.JoinRequest(
        from: player.connection,
        watch: number,
        member: folded,
        requester: player.card,
      )
  }
  let peer = PeerTell(watch:, name:, asking:)
  #(State(..group, told: [peer, ..group.told]), [
    Shell(Watch(watch:, target: step.CharacterNamed(folded))),
    Shell(TellPeer(watch:, tell:)),
  ])
}

/// 0x41a: the service is told, and the invite's window is closed.
fn answer_invite(
  group group: State,
  player player: Player,
  response response: GroupInviteResponse,
) -> #(State, List(Effect)) {
  use <- bool.lazy_guard(response.roles >= roles_limit, fn() {
    #(group, [
      Log(
        LogWarning,
        "an invite answer with a role bit the client never writes",
      ),
    ])
  })
  let invite = groups_rule.InviteId(response.invite_id)
  let group = closing_invite(group:, invite:)
  to_service(group:, player:, command: fn(_me) {
    groups_rule.Answer(
      invite:,
      accept: response.accepted == 1,
      card: player.card,
    )
  })
}

fn closing_invite(group group: State, invite invite: InviteId) -> State {
  case group.invite {
    Some(OpenInvite(invite: open, ..)) if open == invite ->
      State(..group, invite: None)
    Some(_) | None -> group
  }
}

/// The command of the character the service was told of, told to it; with no service it is
/// logged, as the client was taken out of its group when the service was lost.
fn to_service(
  group group: State,
  player player: Player,
  command command: fn(Identity) -> Command,
) -> #(State, List(Effect)) {
  case group.service {
    Up(watch:, me:) -> #(group, [
      tell_groups(watch:, connection: player.connection, command: command(me)),
    ])
    Down(..) | Unwatched -> #(group, [
      Log(LogInfo, "a group request while the groups service is not watched"),
    ])
  }
}

/// An invite or a join request for the character `named` from `sender`'s connection, told to
/// the service. The sender is answered NotDelivered if the connection plays another character
/// now, the sender is ignored or the service is not watched.
fn offered(
  group group: State,
  player player: Player,
  from from: ConnectionId,
  watch watch: Int,
  named named: String,
  sender sender: Card,
  command command: fn(Card) -> Command,
) -> #(State, List(Effect)) {
  let own = character_name.fold(name: player.card.details.name)
  // The ignore list holds characters of this realm only, the one the server holds.
  let ignored =
    sender.identity.realm_id == player.card.identity.realm_id
    && list.contains(player.ignored, sender.identity.character_id)
  let not_delivered =
    Shell(TellConnection(
      to: from,
      tell: group_tell.NotDelivered(watch:, sender: sender.identity),
    ))
  case named == own && !ignored {
    False -> #(group, [not_delivered])
    True -> {
      let #(group, told) =
        to_service(group:, player:, command: fn(_me) { command(player.card) })
      case group.service {
        Up(..) -> #(group, told)
        Down(..) | Unwatched -> #(group, list.append(told, [not_delivered]))
      }
    }
  }
}

/// The tell under `watch`, taken off the list.
fn peer_gone(
  group group: State,
  watch watch: WatchId,
) -> Result(#(State, PeerTell), Nil) {
  use peer <- result.map(
    list.find(group.told, fn(peer) { peer.watch == watch }),
  )
  let told = list.filter(group.told, fn(peer) { peer.watch != watch })
  #(State(..group, told:), peer)
}

fn not_found(peer peer: PeerTell) -> Effect {
  refusal(
    asking: peer.asking,
    name: peer.name,
    result: group_result.PlayerNotFound,
  )
}

/// The result frame of an invite (0x41d) or of a join request (0x456).
fn refusal(
  asking asking: Asking,
  name name: String,
  result result: GroupResult,
) -> Effect {
  case asking {
    Inviting -> invite_result(name:, result:)
    AskingToJoin -> request_result(name:, result:)
  }
}

/// The service answered about `name`: the tells that asked for it need their watch no longer.
fn heard(
  group group: State,
  asking asking: Asking,
  name name: String,
) -> #(State, List(Effect)) {
  let folded = character_name.fold(name:)
  let #(done, told) =
    list.partition(group.told, fn(peer) {
      peer.asking == asking && character_name.fold(name: peer.name) == folded
    })
  #(
    State(..group, told:),
    list.map(done, fn(peer) { Shell(Unwatch(peer.watch)) }),
  )
}

/// `deliver`, then who may stay: the first answer to an entry's `Present`, a join and a leave
/// change it. A join also sends the record of the player's own place.
fn delivery_judged(
  group group: State,
  connection connection: ConnectionId,
  card card: fn(Int) -> Card,
  me me: Identity,
  delivery delivery: groups_rule.Delivery,
  may_play may_play: fn(Int) -> Bool,
  world_of world_of: fn(Int) -> Result(Int, Nil),
) -> #(State, List(Effect)) {
  let #(group, effects) =
    deliver(group:, connection:, card:, me:, delivery:, may_play:, world_of:)
  let judging = fn(place: List(Effect)) {
    let #(group, countdown) =
      judged(group: State(..group, awaiting_entry: False))
    #(group, list.flatten([effects, place, countdown]))
  }
  case delivery {
    groups_rule.Joined(..) -> judging(own_place(group))
    groups_rule.Left(..) -> judging([])
    groups_rule.NoGroup if group.awaiting_entry -> judging([])
    groups_rule.NoGroup
    | groups_rule.Invited(..)
    | groups_rule.InviteResult(..)
    | groups_rule.JoinRequested(..)
    | groups_rule.RequestResult(..)
    | groups_rule.Added(..)
    | groups_rule.Removed(..)
    | groups_rule.Promoted(..)
    | groups_rule.ActionResult(..)
    | groups_rule.FlagsChanged(..)
    | groups_rule.SayAnswered(..)
    | groups_rule.Heard(..)
    | groups_rule.ReportTaken(..)
    | groups_rule.MemberNews(..)
    | groups_rule.Finder(..) -> #(group, effects)
  }
}

/// What the finder decided, as effects of the group feature.
fn finder_said(effects: List(finder.Effect)) -> List(Effect) {
  list.map(effects, fn(effect) {
    case effect {
      finder.Log(level:, text:) -> Log(level:, text:)
      finder.Send(frame:) -> Send(frame:)
      finder.Enters(copy:, entering:) -> Enters(copy:, entering:)
      finder.MovesOut -> MovesOut
    }
  })
}

/// The groups service is told what the character asks of the finder, if anything, when it can
/// be told; `card` gives its card as it is now, from its realm's number.
fn asked_of_finder(
  group group: State,
  connection connection: ConnectionId,
  card card: fn(Int) -> Card,
  ask ask: Option(finder_rule.Ask(Identity)),
) -> List(Effect) {
  case ask, group.service {
    Some(ask), Up(watch:, me:) -> [
      tell_groups(
        watch:,
        connection:,
        command: groups_rule.Finds(card: card(me.realm_id), ask:),
      ),
    ]
    Some(_), Down(..) | Some(_), Unwatched | None, _ -> []
  }
}

/// The state with the membership changed, for a change of the group the player is in.
fn with_membership(
  group: State,
  id: groups_rule.GroupId,
  change: fn(Membership) -> Membership,
) -> State {
  case group.membership {
    Some(membership) if membership.group == id ->
      State(..group, membership: Some(change(membership)))
    Some(_) | None -> group
  }
}

/// The frame of one delivery, and what the feature keeps of it.
fn deliver(
  group group: State,
  connection connection: ConnectionId,
  card card: fn(Int) -> Card,
  me me: Identity,
  delivery delivery: groups_rule.Delivery,
  may_play may_play: fn(Int) -> Bool,
  world_of world_of: fn(Int) -> Result(Int, Nil),
) -> #(State, List(Effect)) {
  case delivery {
    groups_rule.NoGroup -> #(group, [])
    groups_rule.Finder(notice:) -> {
      let #(state, ask, effects) =
        finder.delivered(
          state: group.finder,
          notice:,
          group_id: held_id(group:),
          character_id: me.character_id,
          stands: group.stands,
          may_play:,
          world_of:,
        )
      let told = asked_of_finder(group:, connection:, card:, ask:)
      #(State(..group, finder: state), list.append(told, finder_said(effects)))
    }
    groups_rule.ReportTaken(request:) -> report_taken(group:, request:)
    groups_rule.MemberNews(group: id, members:) ->
      case own_group(group) == Some(id) {
        True -> #(group, member_news(group: id, members:))
        False -> #(group, [])
      }
    groups_rule.SayAnswered(request:, accepted:) ->
      case dict.get(group.lines, request) {
        // A line of a stay before a camp.
        Error(Nil) -> #(group, [])
        Ok(line) -> {
          let answer = case accepted {
            True -> Chats(chat.PartyAccepted(line:))
            False -> refused_line(line:, result: NotInGroup)
          }
          #(State(..group, lines: dict.delete(group.lines, request)), [answer])
        }
      }
    groups_rule.Heard(group: id, from:, spoken:) ->
      case own_group(group) == Some(id) {
        True -> #(group, [Chats(chat.PartyHeard(from:, spoken:))])
        False -> #(group, [])
      }
    groups_rule.Invited(invite:, leader_index:, inviter_index:, members:) -> {
      let inviter = case list.drop(members, inviter_index) {
        [card, ..] -> card.details.name
        [] -> panic as "the service's inviter index names a member of its invite"
      }
      let groups_rule.InviteId(number) = invite
      #(State(..group, invite: Some(OpenInvite(invite:, inviter:))), [
        sent(
          group_invited.message_id,
          GroupInvited(
            invite_id: number,
            leader_index:,
            inviter_index:,
            members: list.map(members, fn(card) { card.details }),
          ),
          group_invited.encode,
        ),
      ])
    }
    groups_rule.InviteResult(name:, result:) -> {
      let group = case result == group_result.ExpiredInvitee {
        True -> State(..group, invite: None)
        False -> group
      }
      let #(group, unwatched) = heard(group:, asking: Inviting, name:)
      #(group, [invite_result(name:, result:), ..unwatched])
    }
    groups_rule.JoinRequested(token:, requester:) -> {
      let groups_rule.Token(number) = token
      let request_shown = Some(requester.details.name)
      #(State(..group, request_shown:), [
        sent(
          group_join_request.message_id,
          GroupJoinRequest(
            request_token: number,
            member: member_record(
              member: groups_rule.Member(card: requester, flags: 0),
              order: 0,
            ),
          ),
          group_join_request.encode,
        ),
      ])
    }
    groups_rule.RequestResult(name:, result:) -> {
      let group = waiting_after(group:, name:, result:)
      let #(group, unwatched) = heard(group:, asking: AskingToJoin, name:)
      #(group, [request_result(name:, result:), ..unwatched])
    }
    groups_rule.Joined(roster:) -> {
      let groups_rule.GroupId(number) = roster.group
      let membership =
        Membership(
          group: roster.group,
          leader: roster.leader,
          members: list.map(roster.members, fn(member) { member.card.identity }),
          factions: dict.from_list(
            list.map(roster.members, fn(member) {
              #(member.card.identity, member.card.details.faction_id)
            }),
          ),
        )
      #(State(..group, membership: Some(membership), invite: None), [
        sent(
          group_join.message_id,
          GroupJoin(
            realm_id: me.realm_id,
            character_id: me.character_id,
            group: GroupInfo(
              group_id: number,
              group_flags: party_flags,
              max_size: roster.max_size,
              loot_rule: 0,
              loot_threshold_rule: 0,
              loot_threshold: 0,
              harvest_rule: 0,
              members: list.index_map(roster.members, fn(member, order) {
                member_record(member:, order:)
              }),
              leader_realm_id: roster.leader.realm_id,
              leader_character_id: roster.leader.character_id,
              group_realm_id: roster.leader.realm_id,
              markers: [],
            ),
          ),
          group_join.encode,
        ),
        CopiesToUnit(group_id: number),
      ])
    }
    groups_rule.Added(group: id, member:, order:) -> {
      let groups_rule.GroupId(number) = id
      let group =
        with_membership(group, id, fn(held) {
          let members = list.append(held.members, [member.card.identity])
          let factions =
            dict.insert(
              held.factions,
              member.card.identity,
              member.card.details.faction_id,
            )
          Membership(..held, members:, factions:)
        })
      #(group, [
        sent(
          group_add.message_id,
          GroupAdd(
            group_id: number,
            word_value: 0,
            member: member_record(member:, order:),
          ),
          group_add.encode,
        ),
      ])
    }
    groups_rule.Removed(group: id, member:, reason:) -> {
      let groups_rule.GroupId(number) = id
      let group =
        with_membership(group, id, fn(held) {
          let members = list.filter(held.members, fn(one) { one != member })
          let factions = dict.delete(held.factions, member)
          Membership(..held, members:, factions:)
        })
      #(group, [
        sent(
          group_remove.message_id,
          GroupRemove(
            group_id: number,
            word_value: 0,
            realm_id: member.realm_id,
            character_id: member.character_id,
            reason:,
          ),
          group_remove.encode,
        ),
      ])
    }
    groups_rule.Left(group: id, reason:) -> #(State(..group, membership: None), [
      left_frame(group: id, reason:),
      CopiesToUnit(group_id: 0),
    ])
    groups_rule.Promoted(group: id, leader:) -> {
      let groups_rule.GroupId(number) = id
      let group =
        with_membership(group, id, fn(held) { Membership(..held, leader:) })
      #(group, [
        sent(
          group_member_promoted.message_id,
          GroupMemberPromoted(
            group_id: number,
            word_value: 0,
            realm_id: leader.realm_id,
            character_id: leader.character_id,
          ),
          group_member_promoted.encode,
        ),
      ])
    }
    groups_rule.ActionResult(group: id, member:, result:) -> {
      let groups_rule.GroupId(number) = id
      #(group, [
        Send(operation_result(group_id: number, member:, result:)),
      ])
    }
    groups_rule.FlagsChanged(
      group: id,
      member:,
      member_index:,
      flags:,
      from_promotion:,
    ) -> {
      let groups_rule.GroupId(number) = id
      #(group, [
        sent(
          group_member_flags_changed.message_id,
          GroupMemberFlagsChanged(
            group_id: number,
            member_index:,
            realm_id: member.realm_id,
            character_id: member.character_id,
            member_flags: flags,
            from_promotion: case from_promotion {
              True -> 1
              False -> 0
            },
          ),
          group_member_flags_changed.encode,
        ),
      ])
    }
  }
}

/// The join requests still waiting after the service's `result` about `name`: the player's
/// own waits from SentToLeader to the next result for that name but Pending, which refuses a
/// second request while the first waits. ExpiredInvitee closes the one shown.
fn waiting_after(
  group group: State,
  name name: String,
  result result: GroupResult,
) -> State {
  let sent = result == group_result.SentToLeader
  let ended =
    group.asked_to_join == Some(name) && result != group_result.Pending
  let asked_to_join = case sent, ended {
    True, _ -> Some(name)
    False, True -> None
    False, False -> group.asked_to_join
  }
  let request_shown = case result == group_result.ExpiredInvitee {
    True -> None
    False -> group.request_shown
  }
  State(..group, asked_to_join:, request_shown:)
}

/// One 0x466 for each member, then one 0x469 for each World they stand in, in the order of
/// each World's first member: one 0x469 covers one World (`opcode.0x469`).
fn member_news(
  group group: GroupId,
  members members: List(groups_rule.Changed),
) -> List(Effect) {
  let groups_rule.GroupId(number) = group
  let places =
    members
    |> list.map(fn(changed) { changed.values.world_id })
    |> list.unique
    |> list.map(fn(world_id) {
      let here =
        list.filter(members, fn(changed) { changed.values.world_id == world_id })
      member_places(group_id: number, world_id:, members: here)
    })
  list.append(list.map(members, member_stats(number, _)), places)
}

/// 0x466: the bars as the half floats the client reads (`opcode.0x466`, 0x1401c9770). Each
/// phase word is 1, as the player's own two are until a 0x171 arrives (0x1403e2c86), which
/// the server does not send: without bit 0 in both the client shows the member in another
/// phase (0x140744860). The fields sent as 0 are in `gaps`.
fn member_stats(group_id: Int, changed: groups_rule.Changed) -> Effect {
  let groups_rule.Changed(member:, values:) = changed
  let half = fn(value) { half_float.client_bits(int.to_float(value)) }
  sent(
    group_member_stats.message_id,
    GroupMemberStats(
      group_id:,
      realm_id: member.realm_id,
      character_id: member.character_id,
      level: values.level,
      effective_level: values.level,
      group_finder_mask: 0,
      unnamed_value: 0,
      stat_1: no_stat,
      stat_2: no_stat,
      stat_3: no_stat,
      stat_4: no_stat,
      stat_5: no_stat,
      health: half(values.health),
      max_health: half(values.max_health),
      shield: half(values.shield),
      max_shield: half(values.max_shield),
      interrupt_armor: half(values.interrupt_armor),
      max_interrupt_armor: half(values.max_interrupt_armor),
      absorption: half(values.absorption),
      max_absorption: half(values.max_absorption),
      mana: half_float.client_bits(values.mana),
      max_mana: half_float.client_bits(values.max_mana),
      healing_absorb: 0,
      max_healing_absorb: 0,
      phases_in: first_phase,
      phases_seen: first_phase,
      path: values.path,
    ),
    group_member_stats.encode,
  )
}

/// 0x469 for the members of one World.
fn member_places(
  group_id group_id: Int,
  world_id world_id: Int,
  members members: List(groups_rule.Changed),
) -> Effect {
  sent(
    group_member_positions.message_id,
    GroupMemberPositions(
      group_id:,
      world_id:,
      members: list.map(members, fn(changed) {
        GroupIdentity(
          realm_id: changed.member.realm_id,
          character_id: changed.member.character_id,
        )
      }),
      positions: list.map(members, fn(changed) {
        GroupPosition(
          x: float32.to_bits(changed.values.x),
          y: float32.to_bits(changed.values.y),
          z: float32.to_bits(changed.values.z),
        )
      }),
      flags: list.map(members, fn(changed) {
        case changed.values.in_combat {
          True -> pve_combat_flag
          False -> 0
        }
      }),
      world_zone_ids: list.map(members, fn(changed) {
        changed.values.world_zone_id
      }),
    ),
    group_member_positions.encode,
  )
}

/// A member as 0x424, 0x427 and 0x405 carry it; `order` is its place in the group, which the
/// client shows as nOrder (0x140607120, 0x1406054d0).
fn member_record(
  member member: groups_rule.Member,
  order order: Int,
) -> GroupMember {
  GroupMember(
    realm_id: member.card.identity.realm_id,
    character_id: member.card.identity.character_id,
    member_flags: member.flags,
    details: member.card.details,
    group_index: order,
  )
}

fn left_frame(
  group group: GroupId,
  reason reason: group_remove_reason.GroupRemoveReason,
) -> Effect {
  let groups_rule.GroupId(number) = group
  sent(
    group_left.message_id,
    GroupLeft(group_id: number, reason:),
    group_left.encode,
  )
}

/// 0x41d; its 64-bit value is one the client's handler does not read.
fn invite_result(name name: String, result result: GroupResult) -> Effect {
  sent(
    group_invite_result.message_id,
    GroupInviteResult(word_id: 0, name:, result:),
    group_invite_result.encode,
  )
}

/// 0x456 for a join request (its last bit 1); its 64-bit value is one the client's handler
/// does not read.
fn request_result(name name: String, result result: GroupResult) -> Effect {
  sent(
    group_request_result.message_id,
    GroupRequestResult(word_id: 0, name:, result:, is_join: 1),
    group_request_result.encode,
  )
}

/// 0x443: what became of something the player `member` asked of the group `group_id`.
pub fn operation_result(
  group_id group_id: Int,
  member member: Identity,
  result result: GroupActionResult,
) -> Frame {
  Frame(
    message_id: group_operation_result.message_id,
    body: bit_stream.must(
      GroupOperationResult(
        group_id:,
        realm_id: member.realm_id,
        character_id: member.character_id,
        result:,
      ),
      group_operation_result.encode,
    ),
  )
}

fn sent(
  message_id: Int,
  message: a,
  encode: fn(a) -> Result(BitArray, bit_stream.EncodeError),
) -> Effect {
  Send(frame.of(message_id:, message:, encode:))
}
