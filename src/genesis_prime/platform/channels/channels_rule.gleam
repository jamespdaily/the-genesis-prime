//// The channels service's rule: the one process that orders what is done to the custom chat
//// channels and knows which of their members are in the world. Channels and memberships are in
//// the database; the service holds who is online, who is owed its list of channels and whether
//// the last settle failed. Each connection's feature watches it (`step.Channels`), tells it a
//// `Message` and turns each `Delivery` into the client's frames. A line on a channel does not
//// pass through it: connections send lines to the channel's process group
//// (`step.CustomChannel`).
////
//// The server supervises it under a supervisor of its own, temporary, with three restarts in
//// 60 s (a choice). It makes one store ask at a time and takes no other input while it waits.
////
//// An **entry** is one character's time in the world on one connection, as that connection
//// counts it: the character, the connection and the number of the entry. A message of an older
//// entry changes nothing, and what the service sends names the entry it is for.
////
//// **Settle** is how the service learns the truth: one store transaction raises the channels
//// service's writer epoch, which every join and leave names, and reads the places of each owed
//// character and the owner of each channel whose leave's end is unknown. A character is owed
//// from its `Enter` until a settle has answered for it, its camp or its connection's end. The
//// first `Enter` starts a timer of 0 ms, whose firing lies behind the entries already in the
//// mailbox, so one settle answers them all.
////
//// ```
//// enter:   conn ── Enter ──▶ channels ── timer 0 ms ──▶ channels
////          channels ── SettleChatChannels ──▶ store ── ChatSettled ──▶ channels
////                   ── FullList ──▶ each owed
//// request: conn ── Request(n) ──▶ channels ── join, leave or list ──▶ store
////          join:   Done(n, Joined | JoinRefused) ──▶ asker
////          leave:  Done(n, Left) ──▶ leaver; passed ownership ──▶ the channel's group;
////                  Flags ──▶ the new owner
////          list:   Done(n, Members | Left) ──▶ asker
//// camp:    conn ── Absent ──▶ channels
//// ```
////
//// Each request taken gets exactly one `Done`. What fails, and what a client sees (the times are
//// guesses the server makes):
//// - **A settle gets no certain answer:** each owed character stays owed, a request meanwhile
////   is `NotRun`, and only the retry timer (5 s) asks again.
//// - **A join or a leave that may or may not have committed** (no answer in 5 s, a worker that
////   ended, a store that is away, a writer epoch that is old): it is never repeated. The asker
////   is owed and settled in the same step, and after its list it gets `Done(n, Uncertain)`.
////   For a leave that settle also reads the channel's owner and sends it its flags, whether or
////   not the leaver is still there.
//// - **A list gets no certain answer,** or the store is not running: `Done(n, NotRun)`.
//// - **A request 5 s old** as the service takes it: `Done(n, NotRun)`, no ask.
//// - **A connection ends:** its character is no longer online, and no one is told.
//// - **The service crashes:** its supervisor restarts it holding nothing. Each connection's
////   watch ends, so each enters again and is sent its list.

import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/step/step.{
  type ConnectionId, type Now, type ServiceInput, type ServiceStep, type TimerId,
  type WatchId, Ask, AskId, Connection, ConnectionId, Effects, EffectsThenAsk,
  Log, LogInfo, LogLine, LogWarning, OwnEffect, Rule, Send, StartServiceTimer,
  Stop, Stopping, TimerId, Unwatch, Watch, WatchId,
}
import genesis_prime/platform/store/store.{type CharacterId}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The service's name in its rule and its log lines.
const rule_name = "channels"

/// How long the service waits, in milliseconds: for the store's answer, before it settles
/// again, and at most between a connection sending a request and the service taking it. All are
/// guesses the server makes.
pub type Settings {
  Settings(ask_ms: Int, retry_ms: Int, request_ms: Int)
}

/// One character's time in the world on one connection, which counts its entries.
pub type Entry {
  Entry(character: CharacterId, connection: ConnectionId, number: Int)
}

/// What the service is told.
pub type Message {
  FromCharacter(entry: Entry, command: Command)
}

/// What a character's connection tells.
pub type Command {
  /// The character, named `name`, is in the world: at each entry from character select and
  /// after a new watch.
  Enter(name: String)
  /// The character left the world for character select.
  Absent
  /// A join, a leave or a member list, numbered by the connection. `sent_ms` is the sender's
  /// monotonic clock.
  Request(number: Int, request: channel_rule.Request, sent_ms: Int)
}

/// What the service sends: a delivery for one entry, or the passed ownership of the channel
/// `channel_id`, which the channel's process group is sent.
pub type Addressed {
  ToEntry(entry: Entry, delivery: Delivery)
  ToMembers(channel_id: Int, actor: String, acted_on: String, action: Int)
}

/// A channel the character holds: the flag word is the character's own on it, and the number is
/// the one the client is asked to give it.
pub type Channel {
  Channel(channel_id: Int, name: String, number: Int, flags: Int)
}

/// What one entry is sent.
pub type Delivery {
  /// The end of the request `number`.
  Done(number: Int, outcome: Outcome)
  /// The channels the character holds, as a settle read them.
  FullList(channels: List(Channel))
  /// The character's flag word on a channel, after the ownership passed to it.
  Flags(channel_id: Int, flags: Int)
}

/// How a request ended. `result` is the client's ChatChannelResult number.
pub type Outcome {
  Joined(channel: Channel)
  JoinRefused(name: String, result: Int)
  Left(channel_id: Int, reason: Int)
  Members(
    channel_id: Int,
    members: List(channel_rule.Listed),
    trailing_bit: Int,
  )
  /// The store was not asked, or a list was not read.
  NotRun
  /// A join or leave that may or may not have committed; the list sent before it tells.
  Uncertain
  /// A channel type the server does not build.
  Unhandled
}

/// Where a character in the world is reached, its entry and name, and the requests whose writes
/// the next settle answers.
type Presence {
  Presence(
    connection: ConnectionId,
    watch: WatchId,
    number: Int,
    name: String,
    uncertain: List(Int),
  )
}

/// What the one ask out is for.
type Asking {
  Settling
  Running(entry: Entry, number: Int, pending: channel_rule.Pending)
}

pub opaque type State {
  State(
    settings: Settings,
    online: Dict(CharacterId, Presence),
    /// Characters in the world whose list no settle has answered for.
    owed: List(CharacterId),
    /// Channels a leave of whose end is unknown, whose owner the next settle reads.
    doubted: List(Int),
    /// The writer epoch of the last settle, which every write names; `None` before one.
    epoch: Option(Int),
    asking: Option(#(step.AskId, Asking)),
    /// The timer of 0 ms that settles the owed characters runs.
    settle_due: Option(TimerId),
    /// The last settle failed, and the retry timer runs.
    retrying: Option(TimerId),
    /// The number of the next watch, timer and ask.
    next_number: Int,
  )
}

/// The rule as its service shell runs it.
pub fn rule() -> step.ServiceRule(
  Settings,
  State,
  store.Request,
  Message,
  store.Answer,
  Addressed,
) {
  Rule(
    name: rule_name,
    settings: Settings(ask_ms: 5000, retry_ms: 5000, request_ms: 5000),
    new:,
    step:,
  )
}

/// No character in the world.
pub fn new(settings: Settings) -> State {
  State(
    settings:,
    online: dict.new(),
    owed: [],
    doubted: [],
    epoch: None,
    asking: None,
    settle_due: None,
    retrying: None,
    next_number: 1,
  )
}

type Out =
  step.Effect(step.ServiceEffect(Addressed))

type Stepped =
  #(State, ServiceStep(store.Request, Addressed))

/// One input in, the new state and what the shell must do out.
pub fn step(
  state state: State,
  input input: ServiceInput(Message, store.Answer),
) -> Stepped {
  let now = input.now
  case input.event {
    Stopping(..) -> #(state, Effects([Stop]))
    step.OwnEvent(step.Started) -> done(state, [])
    step.OwnEvent(step.Told(message: FromCharacter(entry:, command:))) ->
      told(state:, entry:, command:, now:)
    step.OwnEvent(step.ServiceTimerFired(timer:)) ->
      timer_fired(state:, timer:, now:)
    step.OwnEvent(step.ServiceAnswered(ask:, outcome:)) ->
      answered(state:, ask:, outcome:, now:)
    step.WatchEnded(watch:, ..) -> done(watch_ended(state:, watch:), [])
    step.OwnEvent(step.Asked(..)) ->
      panic as "the channels service takes tells only; nothing asks it"
    step.OwnEvent(step.CreatureNotStarted(..))
    | step.OwnEvent(step.UnitNotStarted(..))
    | step.OwnEvent(step.UnitStarted(..)) ->
      panic as "the channels service starts no creature and no unit"
  }
}

fn done(state: State, effects: List(Out)) -> Stepped {
  #(state, Effects(effects))
}

/// Ends the step in an ask of the store, numbered and due `ask_ms` from now.
fn ask(
  state state: State,
  effects effects: List(Out),
  request request: store.ChatRequest,
  asking asking: Asking,
  now now: Now,
) -> Stepped {
  let #(state, number) = numbered(state)
  let id = AskId(number)
  let due = now.monotonic_ms + state.settings.ask_ms
  #(
    State(..state, asking: Some(#(id, asking))),
    EffectsThenAsk(
      effects:,
      ask: Ask(ask: id, request: store.Chat(request:), deadline_ms: due),
    ),
  )
}

fn numbered(state: State) -> #(State, Int) {
  #(State(..state, next_number: state.next_number + 1), state.next_number)
}

fn told(
  state state: State,
  entry entry: Entry,
  command command: Command,
  now now: Now,
) -> Stepped {
  case command {
    Enter(name:) -> enter(state:, entry:, name:)
    Absent | Request(..) ->
      case present(state, entry) {
        Error(Nil) -> dropped(state)
        Ok(presence) ->
          case command {
            Absent ->
              done(forgotten(state, entry.character), [Unwatch(presence.watch)])
            Request(number:, request:, sent_ms:) ->
              requested(
                state:,
                entry:,
                presence:,
                number:,
                request:,
                sent_ms:,
                now:,
              )
            Enter(..) -> panic as "an entry is taken on its own"
          }
      }
  }
}

/// The presence of exactly this entry.
fn present(state: State, entry: Entry) -> Result(Presence, Nil) {
  use presence <- result.try(dict.get(state.online, entry.character))
  case
    presence.connection == entry.connection && presence.number == entry.number
  {
    True -> Ok(presence)
    False -> Error(Nil)
  }
}

fn dropped(state: State) -> Stepped {
  done(state, [
    note(
      LogInfo,
      "the channels service dropped a message of an entry that is not the character's",
    ),
  ])
}

fn note(level: step.LogLevel, text: String) -> Out {
  Log(LogLine(level:, text:, about: step.no_one))
}

fn forgotten(state: State, character: CharacterId) -> State {
  State(
    ..state,
    online: dict.delete(state.online, character),
    owed: list.filter(state.owed, fn(owed) { owed != character }),
  )
}

/// The character entered or watched again: its connection is watched and it is owed its list.
/// An entry no newer than the one held is dropped: connection numbers only rise, and so do the
/// entries a connection counts.
fn enter(state state: State, entry entry: Entry, name name: String) -> Stepped {
  let Entry(character:, connection:, number:) = entry
  let held = dict.get(state.online, character)
  let older = case held {
    Ok(held) -> {
      let ConnectionId(present) = held.connection
      let ConnectionId(entering) = connection
      entering < present || entering == present && number <= held.number
    }
    Error(Nil) -> False
  }
  case older {
    True -> dropped(state)
    False -> {
      let #(state, watch, effects) = case held {
        Ok(held) if held.connection == connection -> #(state, held.watch, [])
        Ok(held) -> {
          let #(state, watch) = watching(state)
          #(state, watch, [
            Watch(watch:, target: Connection(connection)),
            Unwatch(held.watch),
          ])
        }
        Error(Nil) -> {
          let #(state, watch) = watching(state)
          #(state, watch, [Watch(watch:, target: Connection(connection))])
        }
      }
      let presence =
        Presence(connection:, watch:, number:, name:, uncertain: [])
      let state =
        State(
          ..state,
          online: dict.insert(state.online, character, presence),
          owed: list.unique([character, ..state.owed]),
        )
      case state.retrying, state.settle_due {
        Some(_), _ | None, Some(_) -> done(state, effects)
        None, None -> {
          let #(state, number) = numbered(state)
          let timer = TimerId(number)
          done(
            State(..state, settle_due: Some(timer)),
            list.append(effects, [
              OwnEffect(StartServiceTimer(timer:, after_ms: 0)),
            ]),
          )
        }
      }
    }
  }
}

fn watching(state: State) -> #(State, WatchId) {
  let #(state, number) = numbered(state)
  #(state, WatchId(number))
}

/// A connection ended: its character is no longer online.
fn watch_ended(state state: State, watch watch: WatchId) -> State {
  case
    dict.to_list(state.online)
    |> list.find(fn(held) { { held.1 }.watch == watch })
  {
    Ok(#(character, _)) -> forgotten(state, character)
    Error(Nil) -> state
  }
}

/// The settle of the entries, or the retry of a failed one. With nothing to read any more,
/// nothing is asked.
fn timer_fired(
  state state: State,
  timer timer: TimerId,
  now now: Now,
) -> Stepped {
  let settles = state.settle_due == Some(timer)
  let retries = state.retrying == Some(timer)
  let state = case settles {
    True -> State(..state, settle_due: None)
    False -> state
  }
  case settles || retries {
    False -> done(state, [])
    True ->
      case state.owed, state.doubted {
        [], [] -> done(State(..state, retrying: None), [])
        _, _ -> settle(state:, effects: [], now:)
      }
  }
}

fn settle(
  state state: State,
  effects effects: List(Out),
  now now: Now,
) -> Stepped {
  ask(
    state:,
    effects:,
    request: store.SettleChatChannels(
      character_ids: state.owed,
      channel_ids: state.doubted,
    ),
    asking: Settling,
    now:,
  )
}

/// A request of the entry: not run when it is old or nothing is settled for the character,
/// else planned by the channel rule.
fn requested(
  state state: State,
  entry entry: Entry,
  presence presence: Presence,
  number number: Int,
  request request: channel_rule.Request,
  sent_ms sent_ms: Int,
  now now: Now,
) -> Stepped {
  let late = now.monotonic_ms - sent_ms > state.settings.request_ms
  let unsettled =
    state.retrying != None || list.contains(state.owed, entry.character)
  let ended = fn(outcome) { [deliver(entry, Done(number:, outcome:))] }
  case late || unsettled, state.epoch {
    True, _ | False, None -> done(state, ended(NotRun))
    False, Some(epoch) -> {
      let asker =
        channel_rule.Asker(character_id: entry.character, name: presence.name)
      case channel_rule.request(asker:, request:, epoch:) {
        channel_rule.Refuse(tells:) ->
          done(
            state,
            list.flat_map(tells, fn(tell) {
              case tell.message {
                channel_rule.JoinFailed(name:, result:) ->
                  ended(JoinRefused(name:, result:))
                channel_rule.Joined(..)
                | channel_rule.Left(..)
                | channel_rule.Members(..)
                | channel_rule.Action(..)
                | channel_rule.Flag(..) ->
                  panic as "a refused request is a refused join"
              }
            }),
          )
        channel_rule.Unhandled(channel_type:) ->
          done(state, [
            note(
              LogInfo,
              "unhandled: a request of a chat channel of type "
                <> int.to_string(channel_type),
            ),
            ..ended(Unhandled)
          ])
        channel_rule.Ask(request:, pending:) ->
          ask(
            state:,
            effects: [],
            request:,
            asking: Running(entry:, number:, pending:),
            now:,
          )
      }
    }
  }
}

fn deliver(entry: Entry, delivery: Delivery) -> Out {
  OwnEffect(Send(
    to: step.Connection(entry.connection),
    message: ToEntry(entry:, delivery:),
  ))
}

fn answered(
  state state: State,
  ask ask: step.AskId,
  outcome outcome: step.Outcome(store.Answer),
  now now: Now,
) -> Stepped {
  let #(out, asking) = case state.asking {
    Some(asking) -> asking
    None -> panic as "an outcome comes only for the ask out"
  }
  assert out == ask as "the service makes one ask at a time"
  let state = State(..state, asking: None)
  // The server is stopping, and nothing more is sent.
  case outcome, asking {
    step.StoppedWaiting, _ -> done(state, [])
    _, Settling -> settle_answered(state:, outcome:)
    _, Running(entry:, number:, pending:) ->
      request_answered(state:, entry:, number:, pending:, outcome:, now:)
  }
}

fn request_answered(
  state state: State,
  entry entry: Entry,
  number number: Int,
  pending pending: channel_rule.Pending,
  outcome outcome: step.Outcome(store.Answer),
  now now: Now,
) -> Stepped {
  let not_run = fn(warning) {
    done(state, [
      note(LogWarning, warning),
      deliver(entry, Done(number:, outcome: NotRun)),
    ])
  }
  let writes = case pending.wait {
    channel_rule.Joining(..) | channel_rule.Leaving(..) -> True
    channel_rule.Listing(..) -> False
  }
  case outcome {
    step.Answer(store.ForChat(store.ChatStale)) ->
      doubt(state:, entry:, number:, pending:, now:)
    step.Answer(store.ForChat(answer)) ->
      told_of(state:, entry:, number:, pending:, answer:, now:)
    step.NotRunning ->
      not_run("the channels service found no store for a request")
    step.Answer(_)
    | step.EndedBeforeAnswer
    | step.NoAnswerInTime
    | step.StoppedWaiting ->
      case writes {
        True -> doubt(state:, entry:, number:, pending:, now:)
        False -> not_run("the channels service could not read a member list")
      }
  }
}

/// The store's answer to a request, as the channel rule reads it: the end of the asker's
/// request, and what others are told. An answer the request cannot get leaves a write unknown.
fn told_of(
  state state: State,
  entry entry: Entry,
  number number: Int,
  pending pending: channel_rule.Pending,
  answer answer: store.ChatAnswer,
  now now: Now,
) -> Stepped {
  let owner = case answer {
    store.ChatLeft(new_owner: Some(owner)) ->
      dict.get(state.online, owner.character_id)
      |> result.map(fn(presence) { #(owner.character_id, presence) })
    store.ChatLeft(new_owner: None)
    | store.ChatJoined(..)
    | store.ChatDone
    | store.ChatRefused(..)
    | store.ChatConstraintRefused(..)
    | store.ChatMemberships(..)
    | store.ChatMembers(..)
    | store.ChatSettled(..)
    | store.ChatStale -> Error(Nil)
  }
  let online = case owner {
    Ok(#(character, presence)) ->
      dict.from_list([#(character, presence.connection)])
    Error(Nil) -> dict.new()
  }
  let settled = channel_rule.settle(answer:, pending:, online:)
  case settled.error, pending.wait {
    Some(error), channel_rule.Listing(..) ->
      done(state, [
        note(LogWarning, error),
        deliver(entry, Done(number:, outcome: NotRun)),
      ])
    Some(error), channel_rule.Joining(..)
    | Some(error), channel_rule.Leaving(..)
    -> {
      let #(state, step) = doubt(state:, entry:, number:, pending:, now:)
      #(state, after_log(step, note(LogWarning, error)))
    }
    None, _ -> {
      let effects =
        list.map(settled.tells, fn(tell) {
          told_effect(entry:, number:, owner:, tell:)
        })
      done(state, effects)
    }
  }
}

fn after_log(
  step: ServiceStep(store.Request, Addressed),
  log: Out,
) -> ServiceStep(store.Request, Addressed) {
  case step {
    EffectsThenAsk(effects:, ask:) ->
      EffectsThenAsk(effects: [log, ..effects], ask:)
    Effects(effects) -> Effects([log, ..effects])
  }
}

/// One of the channel rule's tells as an effect: the asker's ends its request.
fn told_effect(
  entry entry: Entry,
  number number: Int,
  owner owner: Result(#(CharacterId, Presence), Nil),
  tell tell: channel_rule.Tell,
) -> Out {
  case tell.to, tell.message {
    channel_rule.ToAsker, message ->
      deliver(entry, Done(number:, outcome: ended_with(message)))
    channel_rule.ChannelGroup(channel_id:, ..),
      channel_rule.Action(actor:, acted_on:, action:, ..)
    ->
      OwnEffect(Send(
        to: step.CustomChannel(channel_id),
        message: ToMembers(channel_id:, actor:, acted_on:, action:),
      ))
    channel_rule.ToConnection(..), channel_rule.Flag(channel_id:, flags:) ->
      case owner {
        Ok(#(character, presence)) ->
          deliver(entry_of(character, presence), Flags(channel_id:, flags:))
        Error(Nil) -> panic as "only an owner online is told its flags"
      }
    channel_rule.ChannelGroup(..), _ | channel_rule.ToConnection(..), _ ->
      panic as "the channel rule tells a group a passed ownership and a connection its flags"
  }
}

fn ended_with(message: channel_rule.Message) -> Outcome {
  case message {
    channel_rule.Joined(channel_id:, name:, flags:, number:) ->
      Joined(Channel(channel_id:, name:, number:, flags:))
    channel_rule.JoinFailed(name:, result:) -> JoinRefused(name:, result:)
    channel_rule.Left(channel_id:, reason:) -> Left(channel_id:, reason:)
    channel_rule.Members(channel_id:, members:, trailing_bit:) ->
      Members(channel_id:, members:, trailing_bit:)
    channel_rule.Action(..) | channel_rule.Flag(..) ->
      panic as "an asker is told how its own request ended"
  }
}

/// Nobody knows whether the store committed the write: the asker is owed its list, and the
/// settle asked at once ends its request. A leave's channel has its owner read by that settle.
fn doubt(
  state state: State,
  entry entry: Entry,
  number number: Int,
  pending pending: channel_rule.Pending,
  now now: Now,
) -> Stepped {
  let #(online, owed) = case present(state, entry) {
    Ok(presence) -> {
      let presence =
        Presence(
          ..presence,
          uncertain: list.append(presence.uncertain, [number]),
        )
      #(
        dict.insert(state.online, entry.character, presence),
        list.unique([entry.character, ..state.owed]),
      )
    }
    Error(Nil) -> #(state.online, state.owed)
  }
  let doubted = case pending.wait {
    channel_rule.Leaving(channel_id:) ->
      list.unique([channel_id, ..state.doubted])
    channel_rule.Joining(..) | channel_rule.Listing(..) -> state.doubted
  }
  // The settle asked here answers for those the timer was to settle.
  let state = State(..state, online:, owed:, doubted:, settle_due: None)
  let warning =
    note(
      LogWarning,
      "the channels service does not know whether a write committed",
    )
  case owed, doubted {
    [], [] -> done(state, [warning])
    _, _ -> settle(state:, effects: [warning], now:)
  }
}

fn settle_answered(
  state state: State,
  outcome outcome: step.Outcome(store.Answer),
) -> Stepped {
  case outcome {
    step.Answer(store.ForChat(store.ChatSettled(epoch:, memberships:, owners:))) -> {
      let held =
        list.group(memberships, fn(membership) { membership.character_id })
      let lists =
        list.flat_map(state.owed, fn(character) {
          case dict.get(state.online, character) {
            Error(Nil) -> []
            Ok(presence) -> {
              let entry = entry_of(character, presence)
              // `list.group` gives each group in reverse.
              let channels =
                dict.get(held, character)
                |> result.unwrap([])
                |> list.reverse
                |> list.map(channel_of)
              [
                deliver(entry, FullList(channels:)),
                ..list.map(presence.uncertain, fn(number) {
                  deliver(entry, Done(number:, outcome: Uncertain))
                })
              ]
            }
          }
        })
      let flags =
        list.filter_map(owners, fn(owner) {
          let character = owner.member.character_id
          use presence <- result.map(dict.get(state.online, character))
          deliver(
            entry_of(character, presence),
            Flags(
              channel_id: owner.channel_id,
              flags: channel_rule.flag_word(
                owner: owner.member.is_owner,
                moderator: owner.member.is_moderator,
                muted: owner.member.is_muted,
              ),
            ),
          )
        })
      let online =
        list.fold(state.owed, state.online, fn(online, character) {
          case dict.get(online, character) {
            Ok(presence) ->
              dict.insert(
                online,
                character,
                Presence(..presence, uncertain: []),
              )
            Error(Nil) -> online
          }
        })
      done(
        State(
          ..state,
          online:,
          owed: [],
          doubted: [],
          epoch: Some(epoch),
          retrying: None,
        ),
        list.append(lists, flags),
      )
    }
    step.Answer(_)
    | step.NotRunning
    | step.EndedBeforeAnswer
    | step.NoAnswerInTime
    | step.StoppedWaiting -> {
      let #(state, number) = numbered(state)
      let timer = TimerId(number)
      done(State(..state, retrying: Some(timer)), [
        note(LogWarning, "the channels service could not settle"),
        OwnEffect(StartServiceTimer(timer:, after_ms: state.settings.retry_ms)),
      ])
    }
  }
}

fn entry_of(character: CharacterId, presence: Presence) -> Entry {
  Entry(character:, connection: presence.connection, number: presence.number)
}

fn channel_of(membership: store.ChatMembership) -> Channel {
  Channel(
    channel_id: membership.channel_id,
    name: membership.name,
    number: membership.number,
    flags: channel_rule.flag_word(
      owner: membership.is_owner,
      moderator: membership.is_moderator,
      muted: membership.is_muted,
    ),
  )
}
