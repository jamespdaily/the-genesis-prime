//// What the tests of the channels service's rule and of a connection's channel feature share:
//// entries of characters numbered from 1, the store rows a settle answers with, the inputs of a
//// step of the service's rule and what a step sends to whom, and the frames the feature writes.
//// Character numbers, channel ids and names are the tests' own choices.

import genesis_prime/character/chat/custom_channels.{type Effect}
import genesis_prime/data/message/chat_channel_join_failed
import genesis_prime/data/message/chat_channel_joined
import genesis_prime/data/message/chat_channel_left
import genesis_prime/data/message/chat_channel_result
import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/channels/channels_rule.{
  type Addressed, type Command, type Delivery, type Message, type State, Enter,
  FromCharacter,
}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type AskId, type Event, type ServiceEvent, type TimerId, ConnectionId, Input,
  Now, OwnEvent,
}
import genesis_prime/platform/store/store.{
  type ChatMembership, ChatMember, ChatMembership, ChatOwner,
}
import gleam/list
import gleam/option.{type Option, None, Some}
import support/message_support

pub type Out =
  step.Effect(step.ServiceEffect(Addressed))

/// What one step did: the new state, its effects and the ask it ended with, if any.
pub type Stepped {
  Stepped(
    state: State,
    effects: List(Out),
    ask: Option(step.Ask(store.Request)),
  )
}

pub fn new() -> State {
  channels_rule.new(channels_rule.rule().settings)
}

/// The step on `event` at the monotonic moment `ms`.
pub fn at(
  state state: State,
  ms ms: Int,
  event event: Event(ServiceEvent(Message, store.Answer)),
) -> Stepped {
  let now = Now(monotonic_ms: ms, filetime: 0)
  let #(state, taken) = channels_rule.step(state:, input: Input(now:, event:))
  case taken {
    step.Effects(effects) -> Stepped(state:, effects:, ask: None)
    step.EffectsThenAsk(effects:, ask:) ->
      Stepped(state:, effects:, ask: Some(ask))
  }
}

/// The entry `number` of the character `character` on the connection `on`.
pub fn entry(
  character character: Int,
  on on: Int,
  number number: Int,
) -> channels_rule.Entry {
  channels_rule.Entry(
    character: store.character_id(character),
    connection: ConnectionId(on),
    number:,
  )
}

/// The first entry of the character `character` on the connection of its own number.
pub fn own(character: Int) -> channels_rule.Entry {
  entry(character:, on: character, number: 1)
}

/// The name of the character `character`.
pub fn name_of(character: Int) -> String {
  case character {
    1 -> "Zed Qu"
    2 -> "Abe Cd"
    _ -> "Cy Dee"
  }
}

pub fn told(
  state state: State,
  ms ms: Int,
  entry entry: channels_rule.Entry,
  command command: Command,
) -> Stepped {
  at(state:, ms:, event: OwnEvent(step.Told(FromCharacter(entry:, command:))))
}

pub fn enter(
  state state: State,
  entry entry: channels_rule.Entry,
  name name: String,
) -> Stepped {
  told(state:, ms: 0, entry:, command: Enter(name:))
}

/// The delay of each timer the effects start, with its id.
pub fn timers(stepped: Stepped) -> List(#(TimerId, Int)) {
  list.filter_map(stepped.effects, fn(effect) {
    case effect {
      step.OwnEffect(step.StartServiceTimer(timer:, after_ms:)) ->
        Ok(#(timer, after_ms))
      _ -> Error(Nil)
    }
  })
}

pub fn fired(state state: State, ms ms: Int, timer timer: TimerId) -> Stepped {
  at(state:, ms:, event: OwnEvent(step.ServiceTimerFired(timer:)))
}

pub fn answered(
  state state: State,
  ms ms: Int,
  ask ask: AskId,
  outcome outcome: step.Outcome(store.Answer),
) -> Stepped {
  at(state:, ms:, event: OwnEvent(step.ServiceAnswered(ask:, outcome:)))
}

/// The id of the ask the step ended with.
pub fn ask_id(stepped: Stepped) -> AskId {
  let assert Some(ask) = stepped.ask as "the step ended in an ask"
  ask.ask
}

/// The request to the store the step ended with.
pub fn asked(stepped: Stepped) -> store.ChatRequest {
  let assert Some(step.Ask(request: store.Chat(request:), ..)) = stepped.ask
    as "the step ended in an ask of the chat"
  request
}

pub fn chat(answer: store.ChatAnswer) -> step.Outcome(store.Answer) {
  step.Answer(store.ForChat(answer))
}

pub fn settled(
  epoch epoch: Int,
  memberships memberships: List(ChatMembership),
  owners owners: List(store.ChatOwner),
) -> step.Outcome(store.Answer) {
  chat(store.ChatSettled(epoch:, memberships:, owners:))
}

/// The place of the character in the channel as the store answers it.
pub fn place(
  character character: Int,
  channel channel_id: Int,
  name name: String,
  owner is_owner: Bool,
  number number: Int,
) -> ChatMembership {
  ChatMembership(
    character_id: store.character_id(character),
    channel_id:,
    name:,
    is_owner:,
    is_moderator: False,
    is_muted: False,
    number:,
  )
}

/// The character as the owner of the channel.
pub fn owner(
  channel channel_id: Int,
  character character: Int,
) -> store.ChatOwner {
  ChatOwner(channel_id:, member: member(character, owner: True))
}

/// The character as a member of a channel's list.
pub fn member(character: Int, owner is_owner: Bool) -> store.ChatMember {
  ChatMember(
    character_id: store.character_id(character),
    name: name_of(character),
    is_owner:,
    is_moderator: False,
    is_muted: False,
  )
}

/// The characters entered, each on the connection of its own number, and the one settle that
/// answered them all with `memberships` at epoch 1.
pub fn world(
  characters characters: List(Int),
  memberships memberships: List(ChatMembership),
) -> State {
  let entered =
    list.fold(characters, #(new(), []), fn(acc, character) {
      let stepped =
        enter(state: acc.0, entry: own(character), name: name_of(character))
      #(stepped.state, list.append(acc.1, timers(stepped)))
    })
  let assert [#(timer, _)] = entered.1 as "one settle for the entries"
  let settling = fired(state: entered.0, ms: 0, timer:)
  answered(
    state: settling.state,
    ms: 0,
    ask: ask_id(settling),
    outcome: settled(epoch: 1, memberships:, owners: []),
  ).state
}

/// What the effects send, in order, each to where it goes.
pub fn sends(effects: List(Out)) -> List(#(step.Address, Addressed)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      step.OwnEffect(step.Send(to:, message:)) -> Ok(#(to, message))
      _ -> Error(Nil)
    }
  })
}

/// The delivery to the entry, sent to its connection.
pub fn to(
  entry entry: channels_rule.Entry,
  delivery delivery: Delivery,
) -> #(step.Address, Addressed) {
  #(step.Connection(entry.connection), channels_rule.ToEntry(entry:, delivery:))
}

/// The levels and texts the effects log.
pub fn logs(effects: List(Out)) -> List(#(step.LogLevel, String)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      step.Log(line) -> Ok(#(line.level, line.text))
      _ -> Error(Nil)
    }
  })
}

/// The channel feature's reader of the character `character` on the connection of its own
/// number.
pub fn player(character: Int) -> custom_channels.Player {
  custom_channels.Player(
    connection: ConnectionId(character),
    character_id: store.character_id(character),
    name: name_of(character),
  )
}

/// The feature of the character `character` that entered the world, was sent `channels` and
/// loaded its world.
pub fn holding(
  character character: Int,
  channels channels: List(channels_rule.Channel),
) -> custom_channels.State {
  let player = player(character)
  let #(state, _) =
    custom_channels.entered(state: custom_channels.new(), player:)
  let #(state, _) =
    custom_channels.delivered(
      state:,
      player:,
      addressed: channels_rule.ToEntry(
        entry: own(character),
        delivery: channels_rule.FullList(channels:),
      ),
    )
  custom_channels.terrain_ready(state:).0
}

/// A join of the custom channel `name`, with no password and no number.
pub fn join_request(name: String) -> channel_rule.Request {
  channel_rule.Join(channel_type: 18, name:, password: "", number: 0)
}

/// A leave of the custom channel.
pub fn leave_request(channel_id: Int) -> channel_rule.Request {
  channel_rule.Leave(channel_type: 18, channel_id:)
}

/// The frames the feature's effects write, in order.
pub fn frames(effects: List(Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      custom_channels.Send(frame) -> Ok(frame)
      custom_channels.Log(..) | custom_channels.Shell(..) -> Error(Nil)
    }
  })
}

/// 0x1bc for a custom channel.
pub fn joined_frame(channel: channels_rule.Channel) -> Frame {
  let assert Ok(body) =
    chat_channel_joined.encode(chat_channel_joined.ChatChannelJoined(
      channel_type: 18,
      channel_id: channel.channel_id,
      name: channel.name,
      unread_4: 0,
      flags: channel.flags,
      command_number: channel.number,
    ))
    as "the message encodes"
  Frame(message_id: 0x01BC, body:)
}

/// 0x1bf for a custom channel, a plain leave.
pub fn left_frame(channel_id: Int) -> Frame {
  let assert Ok(body) =
    chat_channel_left.encode(chat_channel_left.ChatChannelLeft(
      channel_type: 18,
      channel_id:,
      reason: 0,
    ))
    as "the message encodes"
  Frame(message_id: 0x01BF, body:)
}

/// 0x1bb for a refused join of a custom channel, with the client's result number.
pub fn refused_frame(name: String, result: Int) -> Frame {
  let assert Ok(body) =
    chat_channel_join_failed.encode(
      chat_channel_join_failed.ChatChannelJoinFailed(
        channel_type: 18,
        name:,
        result: chat_channel_result.from_value(result),
      ),
    )
    as "the message encodes"
  Frame(message_id: 0x01BB, body:)
}

/// The body of the client's 0x1ba: a custom channel's name, no password and no number.
pub fn join_body(name: String) -> BitArray {
  message_support.packed(
    list.flatten([
      [#(14, 18)],
      message_support.basic_text_bits(name),
      message_support.basic_text_bits(""),
      [#(32, 0)],
    ]),
  )
}

/// The body of the client's 0x1be and 0x1d2 for a custom channel.
pub fn channel_body(channel_id: Int) -> BitArray {
  message_support.packed([#(14, 18), #(64, channel_id)])
}
