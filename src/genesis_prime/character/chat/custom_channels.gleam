//// What one character's connection holds of its custom chat channels and does with them. The
//// channels and their members are in the database and the channels service orders what is done
//// to them (genesis_prime/platform/channels/channels_rule); the connection holds the channels
//// its client is given, its requests without an answer, and the limits on what it asks and
//// says. It decides what the service is told, which process groups it is in and what the client
//// is written.
////
//// The service is watched from the character's first world entry to its camp. Each watch is an
//// entry of its own, and only what names the present one is taken.

import genesis_prime/character/chat/chat
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_channel_action
import genesis_prime/data/message/chat_channel_action_taken.{
  ChatChannelActionTaken,
}
import genesis_prime/data/message/chat_channel_flags.{ChatChannelFlags}
import genesis_prime/data/message/chat_channel_join_failed.{
  ChatChannelJoinFailed,
}
import genesis_prime/data/message/chat_channel_left.{ChatChannelLeft}
import genesis_prime/data/message/chat_channel_members.{ChatChannelMembers}
import genesis_prime/data/message/chat_channel_result.{
  type ChatChannelResult, DoesntExist, Muted, Throttled,
}
import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/channels/channels_rule.{
  type Addressed, type Channel, type Command, type Outcome,
}
import genesis_prime/platform/client_connection.{type Allowance}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type EndKind, type LogLevel, type WatchId, LogInfo, WatchId,
}
import genesis_prime/platform/store/store.{type CharacterId}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/data/name_fold
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The connection's watch on the channels service: above the mail's and the guild feature's
/// numbers and below the chat's.
pub const service_watch = WatchId(70)

/// How long after the service is lost the connection watches it again, a guess the server makes.
const retry_ms = 5000

/// The most joins, leaves, member lists and changes sent with no answer yet, and the most sent
/// at once; after that one a second. A guess the server makes, so that one player cannot fill the one
/// service's mailbox.
const request_burst = 10

const requests_a_second = 1

/// A character's lines over all its custom channels: ten at once, then one a second, a guess
/// the server makes.
const line_burst = 10

const lines_a_second = 1

/// The bits of a channel's flag word that stop a send (`opcode.0x1b7`).
const flags_muted = 12

/// The watch on the channels service: none before the character entered the world, open
/// (`again` when it was opened after one ended and nothing has come through it since), or lost
/// while the retry timer runs.
pub type ServiceWatch {
  Unwatched
  Up(again: Bool)
  Down
}

/// What a request with no answer asked.
pub type Wait {
  JoinWait(name: String)
  LeaveWait
  ListWait
  /// A change of a channel the client holds, or of one of its members.
  ChangeWait(channel_id: Int)
}

pub type State {
  State(
    service: ServiceWatch,
    /// The number of the last entry told to the service; it counts for the connection's life.
    entry: Int,
    next_request: Int,
    /// The channels the character holds, in the order given to the client.
    held: List(Channel),
    pending: Dict(Int, Wait),
    /// The names of joins out when a watch ended, which the next full list decides.
    undecided: List(String),
    /// The client has loaded its world since it entered from character select, so it takes a
    /// channel.
    ready: Bool,
    lines: Option(Allowance),
    requests: Option(Allowance),
  )
}

/// What the feature reads of the character and its connection.
pub type Player {
  Player(connection: ConnectionId, character_id: CharacterId, name: String)
}

/// What the connection carries out for the feature.
pub type ShellEffect {
  Watch(watch: WatchId, target: step.Address)
  Unwatch(watch: WatchId)
  /// Tell the channels service, through the watch on it.
  TellChannels(watch: WatchId, message: channels_rule.Message)
  /// Join the process group that the channel's lines are sent to.
  JoinGroup(channel_id: Int)
  LeaveGroup(channel_id: Int)
  StartsRetry(after_ms: Int)
  CancelsRetry
}

/// What one step of the feature decided, in order.
pub type Effect {
  Log(level: LogLevel, text: String)
  Send(frame: Frame)
  Shell(effect: ShellEffect)
}

/// A character that has not entered the world: no channel, nothing watched.
pub fn new() -> State {
  starting(entry: 0)
}

/// `new`, numbering its entries after `entry`: a character entering on a connection that has
/// entered the channels service before.
pub fn starting(entry entry: Int) -> State {
  State(
    service: Unwatched,
    entry:,
    next_request: 0,
    held: [],
    pending: dict.new(),
    undecided: [],
    ready: False,
    lines: None,
    requests: None,
  )
}

/// The character entered the world: the service is watched and told, unless it was told before.
pub fn entered(
  state state: State,
  player player: Player,
) -> #(State, List(Effect)) {
  case state.service {
    Unwatched -> watching(state:, player:, again: False)
    Up(..) | Down -> #(state, [])
  }
}

fn watching(
  state state: State,
  player player: Player,
  again again: Bool,
) -> #(State, List(Effect)) {
  let state = State(..state, service: Up(again:), entry: state.entry + 1)
  #(state, [
    Shell(Watch(watch: service_watch, target: step.Channels)),
    tell(state, player, channels_rule.Enter(name: player.name)),
  ])
}

fn entry(state: State, player: Player) -> channels_rule.Entry {
  channels_rule.Entry(
    character: player.character_id,
    connection: player.connection,
    number: state.entry,
  )
}

fn tell(state: State, player: Player, command: Command) -> Effect {
  Shell(TellChannels(
    watch: service_watch,
    message: channels_rule.FromCharacter(entry: entry(state, player), command:),
  ))
}

/// The character left the world for character select, or its connection gave the world up: the
/// service is told, the channels' groups are left and every request and channel is forgotten.
pub fn left(
  state state: State,
  player player: Player,
) -> #(State, List(Effect)) {
  let service = case state.service {
    Up(..) -> [
      tell(state, player, channels_rule.Absent),
      Shell(Unwatch(watch: service_watch)),
    ]
    Down -> [Shell(CancelsRetry)]
    Unwatched -> []
  }
  let groups =
    list.map(state.held, fn(channel) { Shell(LeaveGroup(channel.channel_id)) })
  #(starting(entry: state.entry), list.append(service, groups))
}

/// The client asked to join or leave a channel, for its members, or for a change of one.
pub fn asked(
  state state: State,
  player player: Player,
  request request: channel_rule.Request,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let wait = case request {
    channel_rule.Join(name:, ..) -> JoinWait(name)
    channel_rule.Leave(..) -> LeaveWait
    channel_rule.ListMembers(..) -> ListWait
    channel_rule.Kick(channel_id:, ..)
    | channel_rule.PassOwner(channel_id:, ..)
    | channel_rule.SetModerator(channel_id:, ..)
    | channel_rule.SetMute(channel_id:, ..)
    | channel_rule.SetPassword(channel_id:, ..) -> ChangeWait(channel_id)
  }
  let taken = case state.service {
    Up(again: False) ->
      case dict.size(state.pending) >= request_burst {
        True -> Error(Nil)
        False ->
          spent(
            state.requests,
            burst: request_burst,
            per_second: requests_a_second,
            now_ms:,
          )
      }
    Up(again: True) | Down | Unwatched -> Error(Nil)
  }
  case taken {
    Ok(requests) -> {
      let number = state.next_request + 1
      let state =
        State(
          ..state,
          next_request: number,
          requests: Some(requests),
          pending: dict.insert(state.pending, number, wait),
        )
      #(state, [
        tell(
          state,
          player,
          channels_rule.Request(number:, request:, sent_ms: now_ms),
        ),
      ])
    }
    Error(Nil) -> #(state, [not_now(wait)])
  }
}

/// One taken from what is left of a limit, which starts full.
fn spent(
  left: Option(Allowance),
  burst burst: Int,
  per_second per_second: Int,
  now_ms now_ms: Int,
) -> Result(Allowance, Nil) {
  option.lazy_unwrap(left, fn() {
    client_connection.fixed_allowance(burst:, per_second:, now_ms:)
  })
  |> client_connection.spend(now_ms:)
}

/// What a request the server does not run is answered with: a join or a change with the
/// client's throttled result, a leave or a member list with nothing.
fn not_now(wait: Wait) -> Effect {
  case wait {
    JoinWait(name:) -> join_failed(name, Throttled)
    ChangeWait(channel_id:) -> change_refused(channel_id, Throttled)
    LeaveWait | ListWait ->
      Log(LogInfo, "a leave or a member list of a channel was not run")
  }
}

/// 0x1d3 with no line, which the client prints only while it holds the channel.
fn change_refused(channel_id: Int, result: ChatChannelResult) -> Effect {
  Send(chat.chat_result_frame(
    channel_type: channel_rule.custom_channel_type,
    channel_id:,
    chat_message_id: 0,
    result:,
  ))
}

fn join_failed(name: String, result: ChatChannelResult) -> Effect {
  sent(
    chat_channel_join_failed.message_id,
    ChatChannelJoinFailed(
      channel_type: channel_rule.custom_channel_type,
      name:,
      result:,
    ),
    chat_channel_join_failed.encode,
  )
}

fn sent(
  message_id: Int,
  message: a,
  encode: fn(a) -> Result(BitArray, bit_stream.EncodeError),
) -> Effect {
  Send(framed(message_id, message, encode))
}

fn framed(
  message_id: Int,
  message: a,
  encode: fn(a) -> Result(BitArray, bit_stream.EncodeError),
) -> Frame {
  Frame(message_id:, body: bit_stream.must(message, encode))
}

/// The service or a channel's group sent something. What names another entry, or comes while the
/// watch is not up, is dropped.
pub fn delivered(
  state state: State,
  player player: Player,
  addressed addressed: Addressed,
) -> #(State, List(Effect)) {
  case addressed {
    channels_rule.ToEntry(entry: named, delivery:) ->
      case state.service, named == entry(state, player) {
        Up(..), True ->
          deliver(State(..state, service: Up(again: False)), delivery)
        Up(..), False | Down, _ | Unwatched, _ -> #(state, [])
      }
    channels_rule.ToMembers(channel_id:, actor:, acted_on:, action:) ->
      case held(state, channel_id) {
        Ok(_) -> #(state, [
          sent(
            chat_channel_action_taken.message_id,
            ChatChannelActionTaken(
              channel_type: channel_rule.custom_channel_type,
              channel_id:,
              actor_name: actor,
              acted_on_name: acted_on,
              action: chat_channel_action.from_value(action),
            ),
            chat_channel_action_taken.encode,
          ),
        ])
        Error(Nil) -> #(state, [])
      }
  }
}

fn deliver(
  state: State,
  delivery: channels_rule.Delivery,
) -> #(State, List(Effect)) {
  case delivery {
    channels_rule.Done(number:, outcome:) ->
      case dict.get(state.pending, number) {
        Error(Nil) -> #(state, [
          Log(
            LogInfo,
            "an answer to the channel request "
              <> int.to_string(number)
              <> ", which waits for none",
          ),
        ])
        Ok(wait) ->
          ended(
            State(..state, pending: dict.delete(state.pending, number)),
            wait,
            outcome,
          )
      }
    channels_rule.FullList(channels:) -> listed(state, channels)
    channels_rule.Kicked(channel_id:) ->
      case held(state, channel_id) {
        Ok(_) ->
          taken_away(state, channel_id, channel_rule.left_kicked)
        Error(Nil) -> #(state, [])
      }
    channels_rule.Flags(channel_id:, flags:) ->
      case held(state, channel_id) {
        Ok(channel) if channel.flags != flags -> #(
          State(
            ..state,
            held: list.map(state.held, fn(held) {
              case held.channel_id == channel_id {
                True -> channels_rule.Channel(..held, flags:)
                False -> held
              }
            }),
          ),
          written(state, flags_frame(channel_id, flags)),
        )
        Ok(_) | Error(Nil) -> #(state, [])
      }
  }
}

/// How the request `wait` ended.
fn ended(state: State, wait: Wait, outcome: Outcome) -> #(State, List(Effect)) {
  case outcome {
    channels_rule.Joined(channel:) -> {
      let #(state, group) = holding(state, channel)
      #(state, list.append(group, written(state, joined_frame(channel))))
    }
    channels_rule.JoinRefused(name:, result:) -> #(state, [
      join_failed(name, chat_channel_result.from_value(result)),
    ])
    channels_rule.Left(channel_id:, reason:) ->
      taken_away(state, channel_id, reason)
    channels_rule.Members(channel_id:, members:, trailing_bit:) -> #(state, [
      sent(
        chat_channel_members.message_id,
        ChatChannelMembers(
          channel_type: channel_rule.custom_channel_type,
          channel_id:,
          names: list.map(members, fn(member) { member.name }),
          member_flags: list.map(members, fn(member) { member.flags }),
          trailing_bit:,
        ),
        chat_channel_members.encode,
      ),
    ])
    channels_rule.NotRun -> #(state, [not_now(wait)])
    channels_rule.Uncertain ->
      case wait {
        JoinWait(name:) -> #(state, unless_held(state, name))
        LeaveWait | ListWait | ChangeWait(..) -> #(state, [])
      }
    channels_rule.ChangeRefused(channel_id:, result:) -> #(state, [
      change_refused(channel_id, chat_channel_result.from_value(result)),
    ])
    channels_rule.Unhandled | channels_rule.Changed -> #(state, [])
  }
}

/// The client is told that the join of `name` did not happen, unless a channel of that name is
/// held, whatever the case.
fn unless_held(state: State, name: String) -> List(Effect) {
  let folded = name_fold.fold(name:)
  case
    list.any(state.held, fn(channel) {
      name_fold.fold(name: channel.name) == folded
    })
  {
    True -> []
    False -> [join_failed(name, Throttled)]
  }
}

fn held(state: State, channel_id: Int) -> Result(Channel, Nil) {
  list.find(state.held, fn(channel) { channel.channel_id == channel_id })
}

/// The channel is held, and its group joined unless it was held.
fn holding(state: State, channel: Channel) -> #(State, List(Effect)) {
  let group = case held(state, channel.channel_id) {
    Ok(_) -> []
    Error(Nil) -> [Shell(JoinGroup(channel.channel_id))]
  }
  let others =
    list.filter(state.held, fn(held) { held.channel_id != channel.channel_id })
  #(State(..state, held: list.append(others, [channel])), group)
}

/// The client's channel is taken, for the reason of the left message.
fn taken_away(
  state: State,
  channel_id: Int,
  reason: Int,
) -> #(State, List(Effect)) {
  let #(state, group) = unholding(state, channel_id)
  #(state, list.append(group, written(state, left_frame(channel_id, reason))))
}

/// The channel is no longer held, and its group left if it was.
fn unholding(state: State, channel_id: Int) -> #(State, List(Effect)) {
  case held(state, channel_id) {
    Ok(_) -> #(
      State(
        ..state,
        held: list.filter(state.held, fn(held) { held.channel_id != channel_id }),
      ),
      [Shell(LeaveGroup(channel_id))],
    )
    Error(Nil) -> #(state, [])
  }
}

/// The client is brought up to the list the service read: the channels it no longer holds are
/// left, those it did not have are given and a changed flag word is told. Then the joins no
/// answer came for are decided by it.
fn listed(state: State, channels: List(Channel)) -> #(State, List(Effect)) {
  let gone =
    list.filter(state.held, fn(old) {
      !list.any(channels, fn(channel) { channel.channel_id == old.channel_id })
    })
  let changes =
    list.flat_map(channels, fn(channel) {
      case held(state, channel.channel_id) {
        Error(Nil) -> [
          Shell(JoinGroup(channel.channel_id)),
          ..written(state, joined_frame(channel))
        ]
        Ok(old) if old.flags != channel.flags ->
          written(state, flags_frame(channel.channel_id, channel.flags))
        Ok(_) -> []
      }
    })
  let left =
    list.flat_map(gone, fn(channel) {
      [
        Shell(LeaveGroup(channel.channel_id)),
        ..written(
          state,
          left_frame(channel.channel_id, channel_rule.left_plainly),
        )
      ]
    })
  let undecided = state.undecided
  let state = State(..state, held: channels, undecided: [])
  let decided = list.flat_map(undecided, unless_held(state, _))
  #(state, list.flatten([left, changes, decided]))
}

/// The frame, for a client that has loaded its world.
fn written(state: State, frame: Frame) -> List(Effect) {
  case state.ready {
    True -> [Send(frame)]
    False -> []
  }
}

fn joined_frame(channel: Channel) -> Frame {
  chat.held_channel_frame(
    channel_type: chat_channel.Custom,
    channel_id: channel.channel_id,
    name: channel.name,
    flags: channel.flags,
    command_number: channel.number,
  )
}

fn left_frame(channel_id: Int, reason: Int) -> Frame {
  framed(
    chat_channel_left.message_id,
    ChatChannelLeft(
      channel_type: channel_rule.custom_channel_type,
      channel_id:,
      reason:,
    ),
    chat_channel_left.encode,
  )
}

fn flags_frame(channel_id: Int, flags: Int) -> Frame {
  framed(
    chat_channel_flags.message_id,
    ChatChannelFlags(
      channel_type: channel_rule.custom_channel_type,
      channel_id:,
      flags:,
    ),
    chat_channel_flags.encode,
  )
}

/// The client loaded its world: at its first load since it entered from character select, it is
/// given the channels held, which a map change keeps.
pub fn terrain_ready(state state: State) -> #(State, List(Effect)) {
  case state.ready {
    True -> #(state, [])
    False -> #(
      State(..state, ready: True),
      list.map(state.held, fn(channel) { Send(joined_frame(channel)) }),
    )
  }
}

/// Whether the character may say a line on the custom channel `channel_id` now: it holds the
/// channel, is not muted on it, and is within its limit of lines.
pub fn may_say(
  state state: State,
  channel_id channel_id: Int,
  now_ms now_ms: Int,
) -> #(State, Result(Nil, ChatChannelResult)) {
  case held(state, channel_id) {
    Error(Nil) -> #(state, Error(DoesntExist))
    Ok(channel) ->
      case int.bitwise_and(channel.flags, flags_muted) {
        0 ->
          spent(
            state.lines,
            burst: line_burst,
            per_second: lines_a_second,
            now_ms:,
          )
          |> result.map(fn(lines) {
            #(State(..state, lines: Some(lines)), Ok(Nil))
          })
          |> result.unwrap(#(state, Error(Throttled)))
        _ -> #(state, Error(Muted))
      }
  }
}

/// Whether the character's client is shown a line told on the custom channel `channel_id`.
pub fn hears(state state: State, channel_id channel_id: Int) -> Bool {
  result.is_ok(held(state, channel_id))
}

/// A watch ended; `Error(Nil)` when it is not the feature's.
pub fn watch_ended(
  state state: State,
  player player: Player,
  watch watch: WatchId,
  end end: EndKind,
) -> Result(#(State, List(Effect)), Nil) {
  case state.service, watch == service_watch {
    Up(again:), True ->
      case end {
        step.Stopped -> Ok(#(state, []))
        step.Crashed -> {
          let joins =
            dict.values(state.pending)
            |> list.filter_map(fn(wait) {
              case wait {
                JoinWait(name:) -> Ok(name)
                LeaveWait | ListWait | ChangeWait(..) -> Error(Nil)
              }
            })
          let state =
            State(
              ..state,
              pending: dict.new(),
              undecided: list.append(state.undecided, joins),
            )
          case again {
            False -> Ok(watching(state:, player:, again: True))
            True ->
              Ok(
                #(State(..state, service: Down), [
                  Shell(StartsRetry(after_ms: retry_ms)),
                ]),
              )
          }
        }
      }
    Up(..), False | Down, _ | Unwatched, _ -> Error(Nil)
  }
}

/// The retry timer fired.
pub fn retry_due(
  state state: State,
  player player: Player,
) -> #(State, List(Effect)) {
  case state.service {
    Down -> watching(state:, player:, again: True)
    Up(..) | Unwatched -> #(state, [])
  }
}
