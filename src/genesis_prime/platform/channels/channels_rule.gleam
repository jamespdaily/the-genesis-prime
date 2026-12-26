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
//// service's writer epoch, which every write names, and reads the places of each owed
//// character and the owner of each channel whose write that may pass the ownership has an
//// unknown end. A character is owed from its `Enter`, or from a change of it whose end is
//// unknown, until a settle has answered for it, its camp or its connection's end. The
//// first `Enter` starts a timer of 0 ms, whose firing lies behind the entries already in the
//// mailbox, so one settle answers them all.
////
//// ```
//// enter:   conn ── Enter ──▶ channels ── timer 0 ms ──▶ channels
////          channels ── SettleChatChannels ──▶ store ── ChatSettled ──▶ channels
////                   ── FullList ──▶ each owed
//// request: conn ── Request(n) ──▶ channels ── join, leave, list or change ──▶ store
////          join:   Done(n, Joined | JoinRefused) ──▶ asker
////          leave:  Done(n, Left) ──▶ leaver; passed ownership ──▶ the channel's group;
////                  Flags ──▶ the new owner
////          list:   Done(n, Members | Left) ──▶ asker
////          change: the line ──▶ the channel's group; Flags or Kicked ──▶ the changed
////                  member when online; Done(n, Changed | ChangeRefused) ──▶ asker
//// camp:    conn ── Absent ──▶ channels
//// ```
////
//// Each request taken gets exactly one `Done`. What fails, and what a client sees:
//// - **A write that may or may not have committed** (no answer in 5 s, a worker that ended, a
////   store that is away, a writer epoch that is old): it is never repeated. The asker is owed
////   and settled in the same step, as is the member a change names when it is in the world, and
////   after its list the asker gets `Done(n, Uncertain)`. For a leave, a kick and a pass that
////   settle also reads the channel's owner and sends it its flags, whether or not the asker is
////   still there.
//// - **A settle or a list gets no certain answer, or a request comes too old:** see
////   `settle_answered`, `request_answered` and `requested`.
//// - **A connection ends:** its character is no longer online, and no one is told.
//// - **The service crashes:** its supervisor restarts it holding nothing. Each connection's
////   watch ends, so each enters again and is sent its list.

import genesis_prime/data/name_fold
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

/// The warning of a settle with no certain answer, which the channels load run counts.
pub const settle_failed = "the channels service could not settle"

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
  /// A join, a leave, a member list or a change, numbered by the connection. `sent_ms` is the
  /// sender's monotonic clock.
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
  /// The character's flag word on a channel, after it changed.
  Flags(channel_id: Int, flags: Int)
  /// The character was kicked from the channel.
  Kicked(channel_id: Int)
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
  /// A write that may or may not have committed; the list sent before it tells.
  Uncertain
  /// A channel type the server does not build.
  Unhandled
  /// A change of a channel or of one of its members is stored.
  Changed
  /// The change was refused with the client's ChatChannelResult number.
  ChangeRefused(channel_id: Int, result: Int)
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
    /// Channels a leave, kick or pass of whose end is unknown, whose owner the next settle
    /// reads.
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
    Absent -> {
      use presence <- of_present(state, entry)
      done(forgotten(state, entry.character), [Unwatch(presence.watch)])
    }
    Request(number:, request:, sent_ms:) -> {
      use presence <- of_present(state, entry)
      requested(state:, entry:, presence:, number:, request:, sent_ms:, now:)
    }
  }
}

/// `then` on the presence of exactly this entry; a message of any other is dropped.
fn of_present(
  state: State,
  entry: Entry,
  then: fn(Presence) -> Stepped,
) -> Stepped {
  case present(state, entry) {
    Ok(presence) -> then(presence)
    Error(Nil) -> dropped(state, entry)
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

fn dropped(state: State, entry: Entry) -> Stepped {
  done(state, [
    note(
      about(entry),
      LogInfo,
      "the channels service dropped a message of an entry that is not the character's",
    ),
  ])
}

fn note(about: step.About, level: step.LogLevel, text: String) -> Out {
  Log(LogLine(level:, text:, about:))
}

/// The character and the connection of an entry, for a log line.
fn about(entry: Entry) -> step.About {
  step.About(
    ..step.no_one,
    connection: Some(entry.connection),
    character_id: Some(store.character_id_number(entry.character)),
  )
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
    True -> dropped(state, entry)
    False -> {
      let #(state, watch, effects) = case held {
        Ok(held) if held.connection == connection -> #(state, held.watch, [])
        Ok(_) | Error(Nil) -> {
          let #(state, number) = numbered(state)
          let watch = WatchId(number)
          let earlier = case held {
            Ok(held) -> [Unwatch(held.watch)]
            Error(Nil) -> []
          }
          #(state, watch, [
            Watch(watch:, target: Connection(connection)),
            ..earlier
          ])
        }
      }
      let presence =
        Presence(connection:, watch:, number:, name:, uncertain: [])
      let state =
        State(
          ..state,
          online: dict.insert(state.online, character, presence),
          owed: case list.contains(state.owed, character) {
            True -> state.owed
            False -> [character, ..state.owed]
          },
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

/// A request of the entry: `NotRun` with no ask when it is over 5 s old as the service takes it
/// (a guess the server makes) or nothing is settled for the character, else planned by the
/// channel rule.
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
            list.flat_map(tells, told_effects(state:, entry:, number:, tell: _)),
          )
        channel_rule.Unhandled(channel_type:) ->
          done(state, [
            note(
              about(entry),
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

/// The end of the ask for a request. A list with no certain answer, or any request with no store
/// running, is `NotRun`; a write with no certain answer is in doubt.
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
      note(about(entry), LogWarning, warning),
      deliver(entry, Done(number:, outcome: NotRun)),
    ])
  }
  case outcome {
    step.Answer(store.ForChat(store.ChatStale)) ->
      doubt(state:, entry:, number:, pending:, effects: [], now:)
    step.Answer(store.ForChat(answer)) ->
      told_of(state:, entry:, number:, pending:, answer:, now:)
    step.NotRunning ->
      not_run("the channels service found no store for a request")
    step.Answer(_)
    | step.EndedBeforeAnswer
    | step.NoAnswerInTime
    | step.StoppedWaiting ->
      case writes(pending.wait) {
        True -> doubt(state:, entry:, number:, pending:, effects: [], now:)
        False -> not_run("the channels service could not read a member list")
      }
  }
}

fn writes(wait: channel_rule.Wait) -> Bool {
  case wait {
    channel_rule.Joining(..)
    | channel_rule.Leaving(..)
    | channel_rule.Changing(..) -> True
    channel_rule.Listing(..) -> False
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
  let settled = channel_rule.settle(answer:, pending:)
  case settled.error {
    Some(error) ->
      case writes(pending.wait) {
        True ->
          doubt(
            state:,
            entry:,
            number:,
            pending:,
            effects: [note(about(entry), LogWarning, error)],
            now:,
          )
        False ->
          done(state, [
            note(about(entry), LogWarning, error),
            deliver(entry, Done(number:, outcome: NotRun)),
          ])
      }
    None -> {
      let effects =
        list.flat_map(settled.tells, told_effects(
          state:,
          entry:,
          number:,
          tell: _,
        ))
      done(state, effects)
    }
  }
}

/// One of the channel rule's tells as its effects: the asker's ends its request, and one to a
/// character that is not in the world has none.
fn told_effects(
  state state: State,
  entry entry: Entry,
  number number: Int,
  tell tell: channel_rule.Tell,
) -> List(Out) {
  case tell.to, tell.message {
    channel_rule.ToAsker, message -> [
      deliver(entry, Done(number:, outcome: ended_with(message))),
    ]
    channel_rule.ChannelGroup(channel_id:, ..),
      channel_rule.Action(actor:, acted_on:, action:, ..)
    -> [
      OwnEffect(Send(
        to: step.CustomChannel(channel_id),
        message: ToMembers(channel_id:, actor:, acted_on:, action:),
      )),
    ]
    channel_rule.ToCharacter(character), channel_rule.Flag(channel_id:, flags:)
    -> to_present(state, character, Flags(channel_id:, flags:))
    channel_rule.ToCharacter(character), channel_rule.Left(channel_id:, ..) ->
      to_present(state, character, Kicked(channel_id:))
    channel_rule.ChannelGroup(..), _ | channel_rule.ToCharacter(..), _ ->
      panic as "the channel rule tells a group an action and a character its flags or its kick"
  }
}

/// The delivery to the character's connection when it is in the world.
fn to_present(
  state: State,
  character: CharacterId,
  delivery: Delivery,
) -> List(Out) {
  case dict.get(state.online, character) {
    Ok(presence) -> [deliver(entry_of(character, presence), delivery)]
    Error(Nil) -> []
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
    channel_rule.Changed -> Changed
    channel_rule.ChangeRefused(channel_id:, result:) ->
      ChangeRefused(channel_id:, result:)
    channel_rule.Action(..) | channel_rule.Flag(..) ->
      panic as "an asker is told how its own request ended"
  }
}

/// Nobody knows whether the store committed the write: the asker is owed its list, as is the
/// member in the world that a change names, and the settle asked at once ends the asker's
/// request. A channel whose ownership the write may have passed has its owner read by that
/// settle. `effects` are carried out first.
fn doubt(
  state state: State,
  entry entry: Entry,
  number number: Int,
  pending pending: channel_rule.Pending,
  effects effects: List(Out),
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
  let InDoubt(named:, passing:) = in_doubt(pending.wait)
  let owed = case named {
    Some(name) -> list.unique(list.append(present_named(online, name), owed))
    None -> owed
  }
  let doubted = case passing {
    Some(channel_id) -> list.unique([channel_id, ..state.doubted])
    None -> state.doubted
  }
  // The settle asked here answers for those the timer was to settle.
  let state = State(..state, online:, owed:, doubted:, settle_due: None)
  let effects =
    list.append(effects, [
      note(
        about(entry),
        LogWarning,
        "the channels service does not know whether a write committed",
      ),
    ])
  case owed, doubted {
    [], [] -> done(state, effects)
    _, _ -> settle(state:, effects:, now:)
  }
}

/// What a write of unknown end may have touched beyond the asker's own places: the member a
/// change names, and the channel whose ownership it may have passed.
type InDoubt {
  InDoubt(named: Option(String), passing: Option(Int))
}

fn in_doubt(wait: channel_rule.Wait) -> InDoubt {
  case wait {
    channel_rule.Leaving(channel_id:) -> InDoubt(None, Some(channel_id))
    channel_rule.Changing(channel_id:, change:) ->
      case change {
        channel_rule.Kicking(name:) | channel_rule.Passing(name:) ->
          InDoubt(Some(name), Some(channel_id))
        channel_rule.Moderating(name:, ..) | channel_rule.Muting(name:, ..) ->
          InDoubt(Some(name), None)
        channel_rule.Passwording(..) -> InDoubt(None, None)
      }
    channel_rule.Joining(..) | channel_rule.Listing(..) -> InDoubt(None, None)
  }
}

/// The character in the world whose name is `name` whatever the case, if any.
fn present_named(
  online: Dict(CharacterId, Presence),
  name: String,
) -> List(CharacterId) {
  let folded = name_fold.fold(name:)
  dict.filter(online, fn(_, presence) {
    name_fold.fold(name: presence.name) == folded
  })
  |> dict.keys
}

/// The end of a settle: each owed character's list, and the end of its uncertain requests. With
/// no certain answer each stays owed, a request meanwhile is `NotRun`, and only the retry timer
/// (5 s, a guess the server makes) asks again.
fn settle_answered(
  state state: State,
  outcome outcome: step.Outcome(store.Answer),
) -> Stepped {
  case outcome {
    step.Answer(store.ForChat(store.ChatSettled(epoch:, memberships:, owners:))) -> {
      let held =
        list.group(memberships, fn(membership) { membership.character_id })
      let #(online, lists) =
        list.map_fold(state.owed, state.online, fn(online, character) {
          case dict.get(online, character) {
            Error(Nil) -> #(online, [])
            Ok(presence) -> {
              let entry = entry_of(character, presence)
              // `list.group` gives each group in reverse.
              let channels =
                dict.get(held, character)
                |> result.unwrap([])
                |> list.reverse
                |> list.map(channel_of)
              let ended =
                list.map(presence.uncertain, fn(number) {
                  deliver(entry, Done(number:, outcome: Uncertain))
                })
              #(
                dict.insert(
                  online,
                  character,
                  Presence(..presence, uncertain: []),
                ),
                [deliver(entry, FullList(channels:)), ..ended],
              )
            }
          }
        })
      let flags =
        list.flat_map(owners, fn(owner) {
          to_present(
            state,
            owner.member.character_id,
            Flags(
              channel_id: owner.channel_id,
              flags: channel_rule.member_flags(owner.member),
            ),
          )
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
        list.append(list.flatten(lists), flags),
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
        note(step.no_one, LogWarning, settle_failed),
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
    flags: channel_rule.membership_flags(membership),
  )
}
