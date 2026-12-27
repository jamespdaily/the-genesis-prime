//// The player's unit beside a connection rule that a test steps by itself, with no process: what
//// the unit's shell does for a real unit (genesis_prime/unit/process), done in the test so that the
//// host's rule is stepped with the messages a unit sends it, and so that what the unit writes
//// and tells appears in the step as the connection's effects.
////
//// ```
//// test ─ event ─▶ step(state, input)
////   a map's notice, a viewer's move, the map's end, a unit's timer ─▶ the unit takes it
////   anything else ─▶ the host's rule takes it
////   each `Tell` of the host to its unit ─▶ the unit takes it (`take`, then the after leaves)
////   each out of the unit ─▶ a write is `SentToLink(Wrote | Entered)`, a message for the character
////                           `SentToCharacter`, a tell of the map or a viewer's unit and a timer the
////                           effect the nested unit made, in the place of the tell that began it
//// ```
////
//// - **The effects come in the order the nested unit made them**: a unit's out is spliced where
////   the host's tell to it stood, and what the host does with the unit's message (the link's
////   writes, a tell back) follows it, so a test reads one list as it read the nested unit's. A
////   real unit's message is taken after the step that told it; `replying_after_the_tells` drives
////   that order for a test that pins what the rest of a read meets.
//// - **A message the unit sends while the host asks waits**: the shell takes no input while an
////   ask is out, so the unit's messages are delivered after the answer's step.
//// - **A unit is made when the host watches it** (`Watch(Unit(address))`, which the map's answer
////   to the join leads to), from the start the host's join ask carried and the placement the answer
////   gave. It stands beside the host state the step returned; a state equal to one
////   that stands beside another unit takes the unit made last (a fixture builds a fresh scene
////   after the unit of an earlier one moved on, and asks for the same state again), so a test that
////   holds two scenes of equal states and different units at once makes each inside `alone`.

import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/link/link as game_link
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type Ask, type ConnectionEffect, type ConnectionEvent, type ConnectionStep,
  type Effect, type Event, type Input, type Now, Effects, EffectsThenAsk, Input,
  OwnEffect, OwnEvent, Watch, Woken,
}
import genesis_prime/platform/store/store
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/exchange.{
  type Answer, type LinkMail, type Message, type Request, type StaySent,
  SentToCharacter, SentToLink,
}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/stage
import genesis_prime/unit/start.{type UnitStart, Placement}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take
import genesis_prime/unit/unit_settings.{type UnitSettings}
import genesis_prime/unit/unit_timer
import gleam/bool
import gleam/dynamic.{type Dynamic}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// What a test hands the unit instead of the host: a send of the map or a viewer to the unit
/// at `address` (a send to an earlier unit's address finds no process), or the end of the unit's
/// map.
pub type ToUnit {
  Sent(address: UnitAddress, sent: StaySent)
  MapEnded
}

/// The event that hands the unit what `to_unit` says, as the tests give a connection one.
pub fn event(
  to_unit to_unit: ToUnit,
) -> Event(ConnectionEvent(Message, Answer)) {
  OwnEvent(Woken(message: coerce(to_unit)))
}

/// What `event` hands the unit, when it is a send of the map or a viewer.
pub fn sent_of(
  event event: Event(ConnectionEvent(Message, Answer)),
) -> Result(StaySent, Nil) {
  case event {
    OwnEvent(Woken(message:)) ->
      case tagged(message, "sent") {
        True -> {
          let assert Sent(sent:, ..) = uncoerce(message)
          Ok(sent)
        }
        False -> Error(Nil)
      }
    OwnEvent(_) | step.WatchEnded(..) | step.Stopping(..) -> Error(Nil)
  }
}

/// What a unit sent the host, kept until the host takes it.
type Sending {
  Linked(stamp: Now, mail: LinkMail)
  Character(stamp: Now, from: UnitAddress, message: character_message.Message)
}

/// The unit beside a connection state, with what it sent the host while the host asked and,
/// for a test that keeps those across steps (`keeping_messages_while_asked`), whether an ask of
/// the host is still out. The
/// rules the units are stepped with are the test's (`use_unit_settings`), not kept with each unit: every
/// step keeps its unit under its state, and the tables the rules hold are far larger than the unit.
type Held {
  Held(
    unit: unit_state.State,
    waiting: List(Sending),
    link: step.ConnectionId,
    asked: Bool,
  )
}

/// The join the host asked of the map last: the map and the start the unit is made from.
type Join {
  Join(map: MapId, start: UnitStart)
}

/// The step in progress: the connection's state, its unit, the effects so far (the last
/// first) and the ask that ends it.
type Run {
  Run(
    state: game_connection.State,
    held: Option(Held),
    unit_settings: UnitSettings,
    effects: List(Effect(ConnectionEffect(Request))),
    ask: Option(Ask(Request)),
    joined: Option(Answered),
    /// Whether the host's step is still handing its tells to the unit, and what the unit sent
    /// meanwhile: the host takes it after the step's last tell, as a real host does (the unit's
    /// reply is a message, taken after the step that told it).
    telling: Bool,
    sent: List(Sending),
  )
}

/// The map's answer to the join, with the join it answers.
type Answered {
  Answered(joined: map_message.Outgoing, join: Join)
}

/// The connection's step on `input`, with the unit beside it. `default_unit_settings` makes the rules
/// of a test that set none (`use_unit_settings`); it is a function because building a test's rules
/// reads whole tables, which a step must not do each time.
pub fn step(
  state state: game_connection.State,
  default_unit_settings default_unit_settings: fn() -> UnitSettings,
  input input: Input(ConnectionEvent(Message, Answer)),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let unit_settings = case
    recall_dynamic("the unit_settings the units are started with")
  {
    Ok(unit_settings) -> uncoerce(unit_settings)
    Error(Nil) -> {
      let unit_settings = default_unit_settings()
      use_unit_settings(unit_settings:)
      unit_settings
    }
  }
  let held = option.map(recall(state), answered_by(held: _, event: input.event))
  let run =
    Run(
      state:,
      held:,
      unit_settings:,
      effects: [],
      ask: None,
      joined: None,
      telling: False,
      sent: [],
    )
  let run = case routed(event: input.event, held:), held {
    ToTheUnit(unit_input), Some(held) ->
      unit_takes(run:, held:, now: input.now, input: unit_input)
    ToTheUnit(..), None | Dropped, _ -> run
    ToTheHost, _ -> hosted(run:, input:)
  }
  let run = delivered_after(run:) |> entry_saves_answered(now: input.now)
  finish(run:)
}

/// The unit beside the host after `event`: an answer ends the host's ask that was out.
fn answered_by(
  held held: Held,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> Held {
  case event {
    OwnEvent(step.Answered(..)) -> Held(..held, asked: False)
    OwnEvent(_) | step.WatchEnded(..) | step.Stopping(..) -> held
  }
}

fn hosted(
  run run: Run,
  input input: Input(ConnectionEvent(Message, Answer)),
) -> Run {
  let run = Run(..run, joined: answered_join(event: input.event))
  let #(state, taken) = game_connection.step(run.state, input)
  let run = Run(..run, state:)
  let run = host_stepped(run:, taken:)
  let run = inbox_answered(run:, taken:, now: input.now)
  // The map answers a leave to the host and tells the unit it was taken out (`Left`), as one
  // step; a map that is not running or ended before it answered ends the unit's map for a unit
  // that has left.
  case run.held {
    Some(held) ->
      after_the_leave(run:, held:, now: input.now, event: input.event)
    None -> run
  }
}

/// The entry's two store asks, the read of the character's due mail and then the read of the
/// account's friends, answered with none, which sends nothing: the driver has no store, and the
/// shell takes no input while an ask is out. A test that answers them itself says so with
/// `hold_the_inbox_ask`.
fn inbox_answered(
  run run: Run,
  taken taken: ConnectionStep(Request),
  now now: Now,
) -> Run {
  use <- bool.guard(
    when: result.is_ok(recall_dynamic("the inbox is left to the test")),
    return: run,
  )
  case entry_read_answer(taken:) {
    Some(event) -> {
      let #(state, answered) =
        game_connection.step(run.state, Input(now:, event:))
      host_stepped(run: Run(..run, state:, ask: None), taken: answered)
      |> inbox_answered(taken: answered, now:)
    }
    None -> run
  }
}

/// The saves the entry ends in, answered as the store answers a save it made: a play judges once
/// what the saved character already proves (`character/achievement_stands`), so over the client's
/// whole tables an entry owes the achievements it finds and the title one of them names. Only the
/// step that takes the map's answer to the join is meant: a later save is left to the test.
fn entry_saves_answered(run run: Run, now now: Now) -> Run {
  case run.joined, option.then(run.ask, save_answer) {
    Some(_), Some(event) -> {
      let #(state, taken) = game_connection.step(run.state, Input(now:, event:))
      host_stepped(run: Run(..run, state:, ask: None), taken:)
      |> delivered_after
      |> entry_saves_answered(now:)
    }
    Some(_), None | None, _ -> run
  }
}

/// The event that says the store made the save of achievements or of a title that `ask` asks for.
fn save_answer(
  ask: Ask(Request),
) -> Option(Event(ConnectionEvent(Message, Answer))) {
  let saved = fn(answer) {
    Some(
      OwnEvent(step.Answered(
        ask: ask.ask,
        outcome: step.Answer(connection_exchange.FromStore(answer)),
      )),
    )
  }
  case ask.request {
    connection_exchange.AskStore(store.Achievements(store.SaveAchievements(..))) ->
      saved(store.ForAchievements(store.AchievementsSaved))
    connection_exchange.AskStore(store.Titles(store.SaveTitle(..))) ->
      saved(store.ForTitles(store.TitleSaved))
    _ -> None
  }
}

/// The event that answers one of the entry's reads with none, when `taken` ends in that ask:
/// the read of the character's due mail or the read of the account's friends and invites.
pub fn entry_read_answer(
  taken taken: ConnectionStep(Request),
) -> Option(Event(ConnectionEvent(Message, Answer))) {
  case taken {
    EffectsThenAsk(ask:, ..) -> {
      let answered = fn(answer) {
        Some(
          OwnEvent(step.Answered(
            ask: ask.ask,
            outcome: step.Answer(connection_exchange.FromStore(answer)),
          )),
        )
      }
      case ask.request {
        connection_exchange.AskStore(store.Mail(store.SettleMail(..))) ->
          answered(
            store.ForMail(
              store.DueMail(
                mails: [],
                gone: [],
                next_in_ms: None,
                destroyed: [],
              ),
            ),
          )
        connection_exchange.AskStore(store.AccountFriends(
          store.LoadAccountFriends(..),
        )) ->
          answered(
            store.ForAccountFriends(
              store.AccountFriendsListed(friends: [], invites: []),
            ),
          )
        _ -> None
      }
    }
    Effects(..) -> None
  }
}

/// The connection once each of the entry's reads that `taken` ends in is answered with none:
/// for a test that steps the connection by hand.
pub fn entry_reads_answered(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
  now now: Now,
) -> game_connection.State {
  case entry_read_answer(taken:) {
    Some(event) -> {
      let #(state, taken) = game_connection.step(state, Input(now:, event:))
      entry_reads_answered(state:, taken:, now:)
    }
    None -> state
  }
}

fn after_the_leave(
  run run: Run,
  held held: Held,
  now now: Now,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> Run {
  case event {
    OwnEvent(step.Answered(outcome:, ..)) ->
      case outcome, held.unit.stage {
        step.Answer(connection_exchange.FromGame(exchange.FromMap(
          map_message.Left,
        ))),
          _
        -> unit_takes(run:, held:, now:, input: unit_input.Left)
        step.NotRunning, stage.Ended | step.EndedBeforeAnswer, stage.Ended ->
          unit_takes(run:, held:, now:, input: unit_input.MapEnded)
        step.Answer(_), _
        | step.NotRunning, _
        | step.NoAnswerInTime, _
        | step.EndedBeforeAnswer, _
        | step.StoppedWaiting, _
        -> run
      }
    OwnEvent(_) | step.WatchEnded(..) | step.Stopping(..) -> run
  }
}

fn host_stepped(run run: Run, taken taken: ConnectionStep(Request)) -> Run {
  let #(effects, ask) = case taken {
    Effects(effects:) -> #(effects, None)
    EffectsThenAsk(effects:, ask:) -> #(effects, Some(ask))
  }
  let run = Run(..run, ask: option.or(run.ask, ask))
  let run = remember_join(run:, ask:)
  let outer = run.telling
  let run =
    list.fold(effects, Run(..run, telling: True), fn(run, effect) {
      carried(run:, effect:)
    })
  let run = Run(..run, telling: outer)
  case outer {
    True -> run
    False -> taken_in_order(run:)
  }
}

/// What the unit sent while the host's step told it, taken one at a time in the order it was
/// sent; each one's step may tell the unit again and is taken whole before the next.
fn taken_in_order(run run: Run) -> Run {
  case run.sent {
    [] -> run
    [first, ..rest] ->
      taken_in_order(run: host_takes(
        run: Run(..run, sent: rest),
        sending: first,
      ))
  }
}

fn carried(
  run run: Run,
  effect effect: Effect(ConnectionEffect(Request)),
) -> Run {
  case effect {
    OwnEffect(step.Tell(
      to: step.Unit(address:),
      request: connection_exchange.AskGame(exchange.TellUnit(told:, stamp:, ..)),
    )) ->
      case run.held {
        Some(held) if held.unit.address == address ->
          unit_told(run:, held:, now: stamp, told:)
        Some(_) | None -> Run(..run, effects: [effect, ..run.effects])
      }
    Watch(watch:, target: step.Unit(address:)) ->
      case watch == connection_state.unit_watch {
        True -> Run(..started(run:, address:), effects: [effect, ..run.effects])
        False -> Run(..run, effects: [effect, ..run.effects])
      }
    OwnEffect(..) | Watch(..) | step.Unwatch(..) | step.Log(..) | step.Stop ->
      Run(..run, effects: [effect, ..run.effects])
  }
}

/// The unit the host just watched: made from the join's start and the map's answer.
fn started(run run: Run, address address: UnitAddress) -> Run {
  case run.joined {
    Some(Answered(joined:, join:)) -> {
      let assert map_message.Joined(
        unit:,
        loadout:,
        address: joined_address,
        incarnation:,
        clock_origin_ms:,
        buildings:,
      ) = joined
        as "the host watches the unit of the answer it took"
      assert joined_address == address
      let unit_settings = run.unit_settings
      let assert Ok(made) =
        unit_entry.start(
          start: join.start,
          placement: Placement(
            map: join.map,
            address:,
            incarnation:,
            unit:,
            loadout:,
            clock_origin_ms:,
            buildings:,
          ),
          unit_settings:,
        )
        as "the tables hold the unit's rows"
      Run(
        ..run,
        held: Some(Held(
          unit: made,
          waiting: [],
          link: step.ConnectionId(0),
          asked: False,
        )),
      )
    }
    None -> panic as "the host watched a unit with no join answered"
  }
}

/// The unit takes the host's tell `told` at `now`; what it does follows in place.
fn unit_told(
  run run: Run,
  held held: Held,
  now now: Now,
  told told: unit_message.HostTold,
) -> Run {
  let input = case told {
    unit_message.FromLinkTold(message:) -> unit_input.FromLink(message:)
    unit_message.IntentTold(intent:) -> unit_input.Intended(intent:)
    unit_message.FromCharacterTold(message:) ->
      unit_input.FromCharacter(message:)
  }
  unit_takes(run:, held:, now:, input:)
}

/// One input through the unit's taker, then its after leaves, then its outs in order.
fn unit_takes(
  run run: Run,
  held held: Held,
  now now: Now,
  input input: unit_input.Input,
) -> Run {
  let before = held.unit.stage
  let held_while_entering = unit_entry.held(state: held.unit)
  let #(unit, outs) =
    take.take(state: held.unit, unit_settings: run.unit_settings, now:, input:)
  let #(unit, settled) = case unit.stage {
    stage.Stopped -> #(unit, [])
    stage.Entering(..) | stage.Entered | stage.Ended -> {
      let #(settled_state, settled_outs) =
        take.settled(state: unit, unit_settings: run.unit_settings, now:)
      unit_entry.holding(state: settled_state, outs: settled_outs)
    }
  }
  let burst = case before, unit.stage {
    stage.Entering(..), stage.Entered -> True
    stage.Entering(..), _
    | stage.Entered, _
    | stage.Ended, _
    | stage.Stopped, _
    -> False
  }
  let held = Held(..held, unit:)
  let run = Run(..run, held: Some(held))
  let outs = list.append(outs, settled)
  // The burst is one message: every frame the step writes, ahead of its other outs, and the
  // frames the unit held while entering follow it as one message.
  case burst {
    True -> {
      let #(writes, others) =
        list.partition(outs, fn(each) {
          case each {
            out.Write(..) -> True
            out.ToCharacter(..)
            | out.TellMap(..)
            | out.TellMove(..)
            | out.StartTimer(..)
            | out.CancelTimer(..)
            | out.Log(..)
            | out.End(..) -> False
          }
        })
      let run = outs_carried(run:, now:, burst:, outs: writes, pending: [])
      let run =
        outs_carried(
          run:,
          now:,
          burst: False,
          outs: list.map(held_while_entering, fn(frame) { out.Write(frame:) }),
          pending: [],
        )
      outs_carried(run:, now:, burst: False, outs: others, pending: [])
    }
    False -> outs_carried(run:, now:, burst:, outs:, pending: [])
  }
}

/// The outs of one step of the unit in order: a run of writes is one message to the link,
/// `Entered` when the step is the one that left `Entering` and it is the first run.
fn outs_carried(
  run run: Run,
  now now: Now,
  burst burst: Bool,
  outs outs: List(Out),
  pending pending: List(Frame),
) -> Run {
  case outs {
    [] -> flushed(run:, now:, burst:, pending:).0
    [out.Write(frame:), ..rest] ->
      outs_carried(run:, now:, burst:, outs: rest, pending: [frame, ..pending])
    [other, ..rest] -> {
      let #(run, burst) = flushed(run:, now:, burst:, pending:)
      let run = out_carried(run:, now:, out: other)
      outs_carried(run:, now:, burst:, outs: rest, pending: [])
    }
  }
}

fn flushed(
  run run: Run,
  now now: Now,
  burst burst: Bool,
  pending pending: List(Frame),
) -> #(Run, Bool) {
  case pending, run.held {
    [], _ -> #(run, burst)
    [_, ..], Some(held) -> {
      let frames = list.reverse(pending)
      let from = held.unit.address
      let mail = case burst {
        True -> exchange.Entered(from:, frames:)
        False -> exchange.Wrote(from:, frames:)
      }
      #(host_takes(run:, sending: Linked(stamp: now, mail:)), False)
    }
    [_, ..], None -> panic as "the unit wrote with no unit held"
  }
}

fn out_carried(run run: Run, now now: Now, out out: Out) -> Run {
  let assert Some(held) = run.held as "the unit's out has a unit"
  let unit = held.unit
  case out {
    out.ToCharacter(message:) ->
      host_takes(
        run:,
        sending: Character(stamp: now, from: unit.address, message:),
      )
    out.TellMap(request:) ->
      Run(..run, effects: [
        OwnEffect(step.Tell(
          to: step.Map(map: unit.map, incarnation: unit.incarnation),
          request:,
        )),
        ..run.effects
      ])
    out.TellMove(to:, move:) ->
      Run(..run, effects: [
        OwnEffect(step.Tell(
          to: step.Unit(address: to),
          request: connection_exchange.AskGame(exchange.TellMove(move:)),
        )),
        ..run.effects
      ])
    out.StartTimer(timer:, after_ms:) ->
      Run(..run, effects: [
        OwnEffect(step.StartTimer(timer:, after_ms:)),
        ..run.effects
      ])
    out.CancelTimer(timer:) ->
      Run(..run, effects: [OwnEffect(step.CancelTimer(timer:)), ..run.effects])
    out.Log(level:, text:) ->
      Run(..run, effects: [
        step.Log(step.LogLine(
          level:,
          text:,
          about: step.About(
            ..step.no_one,
            unit: Some(unit.address),
            map: Some(unit.map),
          ),
        )),
        ..run.effects
      ])
    out.Write(..) | out.End(..) ->
      panic as "a write is a run and the taker turned an end into its last message"
  }
}

/// Whether what the unit sent waits for the step's last tell: a message for the character does
/// (the character's answer to it is a tell back, which the rest of the step's tells precede), and
/// whatever the unit sent after one waits behind it. The unit's writes before it are taken in
/// place, so a step's frames come in the order the unit made them.
fn held_back(run run: Run, sending sending: Sending) -> Bool {
  use <- bool.guard(
    when: !run.telling || !replies_after_the_tells(),
    return: False,
  )
  case sending, run.sent {
    Character(..), _ -> True
    Linked(..), [_, ..] -> True
    Linked(..), [] -> False
  }
}

/// The host takes what the unit sent, unless it is asking: the shell takes no input while an ask
/// is out, so the message waits until the answer.
fn host_takes(run run: Run, sending sending: Sending) -> Run {
  use <- bool.lazy_guard(when: held_back(run:, sending:), return: fn() {
    Run(..run, sent: list.append(run.sent, [sending]))
  })
  case run.ask, run.held {
    Some(_), Some(held) | None, Some(Held(asked: True, ..) as held) ->
      Run(
        ..run,
        held: Some(Held(..held, waiting: list.append(held.waiting, [sending]))),
      )
    Some(_), None -> run
    None, _ -> {
      let #(stamp, message) = case sending {
        Linked(stamp:, mail:) -> #(stamp, SentToLink(stamp:, mail:))
        Character(stamp:, from:, message:) -> #(
          stamp,
          SentToCharacter(stamp:, from:, message:),
        )
      }
      let #(state, taken) =
        game_connection.step(
          run.state,
          Input(now: stamp, event: OwnEvent(Woken(message:))),
        )
      host_stepped(run: Run(..run, state:), taken:)
    }
  }
}

/// What the unit sent while the host asked, taken after the answer, in the order it was sent.
fn delivered_after(run run: Run) -> Run {
  case run.ask, run.held {
    None, Some(Held(waiting: [first, ..rest], asked: False, ..) as held) ->
      delivered_after(run: host_takes(
        run: Run(..run, held: Some(Held(..held, waiting: rest))),
        sending: first,
      ))
    None, Some(Held(waiting: [], ..))
    | None, Some(Held(asked: True, ..))
    | None, None
    | Some(_), _
    -> run
  }
}

fn finish(run run: Run) -> #(game_connection.State, ConnectionStep(Request)) {
  case run.held {
    Some(held) -> {
      let asked =
        held.asked
        || { option.is_some(run.ask) && keeps_messages_while_asked() }
      remember(run.state, Held(..held, asked:))
    }
    None -> Nil
  }
  let effects = list.reverse(run.effects)
  let taken = case run.ask {
    Some(ask) -> EffectsThenAsk(effects:, ask:)
    None -> Effects(effects:)
  }
  #(run.state, taken)
}

/// Where an event goes: what a test gave the unit (a send, the end of its map, a timer of its
/// own) the unit takes, a send to an earlier unit's address finds no process, and the rest is the
/// host's.
type Routed {
  ToTheUnit(unit_input.Input)
  Dropped
  ToTheHost
}

fn routed(
  event event: Event(ConnectionEvent(Message, Answer)),
  held held: Option(Held),
) -> Routed {
  case event {
    OwnEvent(Woken(message:)) ->
      case tagged(message, "sent"), tagged(message, "map_ended") {
        True, _ -> {
          let assert Sent(address:, sent:) = uncoerce(message)
          case held {
            Some(held) if held.unit.address == address ->
              ToTheUnit(unit_input.Sent(address:, sent:))
            Some(_) | None -> Dropped
          }
        }
        False, True -> ToTheUnit(unit_input.MapEnded)
        False, False -> ToTheHost
      }
    OwnEvent(step.TimerFired(timer:)) ->
      case host_timer(timer:), unit_timer.of(timer:), held {
        False, Ok(owned), Some(_) ->
          ToTheUnit(unit_input.TimerFired(timer: owned))
        True, _, _ | False, Error(Nil), _ | False, Ok(_), None -> ToTheHost
      }
    // The watch a test ends to end the player's map is the unit's own watch on its map: a unit
    // that has begun takes it as the end of its map, and one that has not is the host's loss.
    step.WatchEnded(watch:, ..) ->
      case watch == connection_state.unit_watch, held {
        True, Some(held) ->
          case held.unit.stage {
            stage.Entered | stage.Ended -> ToTheUnit(unit_input.MapEnded)
            stage.Entering(..) | stage.Stopped -> ToTheHost
          }
        True, None | False, _ -> ToTheHost
      }
    OwnEvent(_) | step.Stopping(..) -> ToTheHost
  }
}

/// Whether the timer is one of the host's own: the stay's save and quest reset, the character's deadlines, the claim's, a report deadline, a held invite's and a removal countdown's.
fn host_timer(timer timer: step.TimerId) -> Bool {
  list.contains(
    [
      connection_state.save_timer,
      connection_state.quest_reset_timer,
      game_link.claim_timer,
    ],
    timer,
  )
  || result.is_ok(connection_state.deadline_of(timer:))
  || result.is_ok(connection_state.report_deadline_of(timer:))
  || result.is_ok(connection_state.invite_timer_of(timer:))
  || result.is_ok(connection_state.guild_invite_timer_of(timer:))
  || result.is_ok(connection_state.removal_timer_of(timer:))
}

fn answered_join(
  event event: Event(ConnectionEvent(Message, Answer)),
) -> Option(Answered) {
  case event {
    OwnEvent(step.Answered(
      outcome: step.Answer(connection_exchange.FromGame(exchange.FromMap(
        map_message.Joined(..) as joined,
      ))),
      ..,
    )) ->
      case recall_join() {
        Ok(join) -> Some(Answered(joined:, join:))
        Error(Nil) -> None
      }
    OwnEvent(_) | step.WatchEnded(..) | step.Stopping(..) -> None
  }
}

/// The join the host asked of the map is kept, to make the unit of the answer from.
fn remember_join(run run: Run, ask ask: Option(Ask(Request))) -> Run {
  case ask {
    Some(step.Ask(
      request: connection_exchange.AskGame(exchange.AskMap(
        map:,
        message: map_message.Join(start:, ..),
      )),
      ..,
    ))
    | Some(step.Ask(
        request: connection_exchange.AskGame(exchange.AskMapRun(
          map:,
          message: map_message.Join(start:, ..),
          ..,
        )),
        ..,
      )) -> {
      remember_the_join(Join(map:, start:))
      run
    }
    Some(_) | None -> run
  }
}

/// The entry's read of the due mail is no longer answered by the driver for the rest of this test:
/// the test holds the ask and answers it.
pub fn hold_the_inbox_ask() -> Nil {
  replace_dynamic("the inbox is left to the test", True)
}

/// Keeps what the unit sends while an ask of the host is out across steps, from this step on,
/// until the host takes the answer, as the shell does: a test that holds an ask and fires the
/// unit's timer behind it. Without it the unit's message of a later step reaches the host at once.
pub fn keeping_messages_while_asked() -> Nil {
  replace_dynamic("the unit's messages wait while the host asks", True)
}

/// The rules the units of this test are made and stepped with from now on, which are those of the
/// settings its connection is accepted with.
pub fn use_unit_settings(unit_settings unit_settings: UnitSettings) -> Nil {
  replace_dynamic("the unit_settings the units are started with", unit_settings)
}

/// The unit beside `state` replaced by `unit`, which made `outs` at `now` by a rule a test runs on
/// it directly, and the outs carried as the unit's own are: the connection's step and the state
/// it leaves.
pub fn carried_outs(
  state state: game_connection.State,
  now now: Now,
  unit unit: unit_state.State,
  outs outs: List(Out),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Some(held) = recall(state)
    as "a unit stands beside the state that made the outs"
  let run =
    Run(
      state:,
      held: Some(Held(..held, unit:)),
      unit_settings: recalled_unit_settings(),
      effects: [],
      ask: None,
      joined: None,
      telling: False,
      sent: [],
    )
  let run = outs_carried(run:, now:, burst: False, outs:, pending: [])
  finish(run:)
}

/// Whether a test has the unit's messages for the character taken after the host's step's last
/// tell, as a real host takes them.
fn replies_after_the_tells() -> Bool {
  flag_set("the unit's replies are taken after the tells")
}

fn keeps_messages_while_asked() -> Bool {
  flag_set("the unit's messages wait while the host asks")
}

/// Whether a test has set the flag of this name; unset is `False`.
fn flag_set(name: String) -> Bool {
  case recall_dynamic(name) {
    Ok(on) -> uncoerce(on)
    Error(Nil) -> False
  }
}

/// What `make` does with the unit's messages for the character taken after the host's step's last
/// tell, as a real host takes them: a unit is a process, its message is taken after the step that
/// told it, so the rest of a read is told to the stay it was sent in before the character's answer
/// to the first frame (a `Leave`) reaches the unit. The driver's own order takes each message at
/// once, in the place of the tell that began it.
pub fn replying_after_the_tells(make make: fn() -> a) -> a {
  replace_dynamic("the unit's replies are taken after the tells", True)
  let made = make()
  replace_dynamic("the unit's replies are taken after the tells", False)
  made
}

fn recalled_unit_settings() -> UnitSettings {
  case recall_dynamic("the unit_settings the units are started with") {
    Ok(unit_settings) -> uncoerce(unit_settings)
    Error(Nil) ->
      panic as "a unit stands beside a state, so a step has set the unit_settings"
  }
}

/// The unit beside `state`, for a test that reads it.
pub fn unit_of(state state: game_connection.State) -> Option(unit_state.State) {
  option.map(recall(state), fn(held) { held.unit })
}

/// The unit beside `state` changed by `change`, for a test that plants one.
pub fn with_unit(
  state state: game_connection.State,
  change change: fn(unit_state.State) -> unit_state.State,
) -> game_connection.State {
  case recall(state) {
    Some(held) -> {
      replace_dynamic(state, Held(..held, unit: change(held.unit)))
      state
    }
    None -> panic as "no unit stands beside the state"
  }
}

/// What `make` returns, with every unit that stands beside a state kept as it was: a helper
/// that builds a state of its own (a fixture read from an entry) makes a state equal to one the
/// test holds, and would otherwise replace the unit beside that one.
pub fn unharmed(make make: fn() -> a) -> a {
  let before = kept_dynamic()
  let made = make()
  put_back_dynamic(before)
  made
}

/// What `make` returns, made with no unit standing beside any state, and every unit kept as it
/// was before: a scene of a test whose state equals one of another scene's, with a different
/// unit, is made and read inside this, so it does not depend on the other scenes' order.
pub fn alone(make make: fn() -> a) -> a {
  unharmed(fn() {
    clear_units_dynamic()
    make()
  })
}

// ---- the process dictionary ----

fn recall(state state: game_connection.State) -> Option(Held) {
  case recall_dynamic(state) {
    Ok(held) -> Some(uncoerce(held))
    Error(Nil) -> None
  }
}

fn remember(state state: game_connection.State, held held: Held) -> Nil {
  replace_dynamic(state, held)
}

fn recall_join() -> Result(Join, Nil) {
  recall_dynamic("the join the host asked last") |> result.map(uncoerce)
}

fn remember_the_join(join join: Join) -> Nil {
  let _differs = remember_dynamic("the join the host asked last", join)
  Nil
}

@external(erlang, "unit_driver_ffi", "recall")
fn recall_dynamic(key: a) -> Result(Dynamic, Nil)

@external(erlang, "unit_driver_ffi", "remember")
fn remember_dynamic(key: a, value: b) -> Bool

@external(erlang, "unit_driver_ffi", "replace")
fn replace_dynamic(key: a, value: b) -> Nil

@external(erlang, "unit_driver_ffi", "kept")
fn kept_dynamic() -> Dynamic

@external(erlang, "unit_driver_ffi", "clear_units")
fn clear_units_dynamic() -> Nil

@external(erlang, "unit_driver_ffi", "put_back")
fn put_back_dynamic(before: Dynamic) -> Nil

@external(erlang, "unit_driver_ffi", "coerce")
fn coerce(value: a) -> b

@external(erlang, "unit_driver_ffi", "coerce")
fn uncoerce(value: a) -> b

@external(erlang, "unit_driver_ffi", "tagged")
fn tagged(value: a, tag: String) -> Bool
