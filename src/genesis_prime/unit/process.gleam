//// The unit as a process of its own: the rule of a service shell
//// (genesis_prime/platform/service/shell) that owns one player's unit for one stay, from the map's start
//// to the unit's last message. It decides nothing the unit's taker does not (genesis_prime/unit/take):
//// it turns what reaches the shell into the taker's `Input`, runs the after leaves, and turns
//// the taker's `Out`s into the shell's effects, in the order the step made them. It asks
//// nothing and waits for nothing (`QuietServiceRule`), and imports no process module.
////
//// ```
//// map's shell ─ StartUnit ─▶ unit supervisor ─ Settings from the launch ─▶ shell joins Unit(address)
////  Started:  Watch(map's run), Watch(the player's connection), StartServiceTimer(entry deadline)
////  Told / TellStamped(mail)   ─▶ take(Input of the mail) ─▶ settled ─▶ effects
////  ServiceTimerFired(timer)   ─▶ entry deadline, or take(TimerFired(family of the timer))
////  WatchEnded(map's run, end) ─▶ Crashed: take(MapLost); Stopped: take(MapEnded)
////  WatchEnded(connection)     ─▶ take(CharacterEnded)
////  Stopping                   ─▶ take(MapEnded), then Stop; the unit supervisor's stop is the world's
////                                end, or its own restart (the world stops its units before its maps)
//// outs ─▶ Write*  ─▶ Send(Connection(link), ToLink(stamp, Wrote | Entered))   one message per run
////         ToCharacter ─▶ Send(Connection(link), ToCharacter(stamp, m))
////         TellMap ─▶ Send(Map(map, incarnation), ToMap(m))    TellMove ─▶ Send(Unit(to), ToUnit(move))
////         StartTimer / CancelTimer ─▶ StartServiceTimer / CancelServiceTimer    Log ─▶ Log
//// ```
////
//// - **Order**: a step's outs go in the order the step made them, so `[Write f1, ToCharacter m,
////   Write f2]` is `Wrote([f1])`, `ToCharacter(m)`, `Wrote([f2])` and the character's reply to
////   `m` is written after f1 and before f2.
//// - **The first run of writes of a `Begin` is `Entered`**, never a `Wrote`: the link drops a
////   `Wrote` until it holds the unit, so the client would get no 0xAD (the link's `Entered` arm,
////   genesis_prime/link/link). The standing spells that follow in the same step are in the run.
//// - **The held writes follow the burst**: what the unit took and wrote while `Entering` (the
////   map's news of the others) is one `Wrote` right after the `Entered`, so the link writes it
////   after the character's frames of the entry, whichever of the news and the `Begin` came first.
//// - **The after leaves** run after each input of a unit that has not stopped, whatever its
////   stage: the casts whose persistence stopped holding end, each creature is told what the
////   casts hold on it, the sight is rechecked (`take` `settled`), in that order. A unit still
////   `Entering` holds the writes they make for after its burst.
//// - **A unit's last message is the last thing it sends**: the taker's terminal message
////   (`UnitEnded`, `MapEnded`, `MapLost`, `UnitFailed`) is followed by `Stop`, once, and only by a unit that
////   has begun. A unit that has not begun stops silent, and its host takes the end of its watch
////   as the unit's loss. Every input after the last message is dropped (stage `Stopped`).
//// - **A deadline passes**: a unit still `Entering` when the entry deadline fires logs an error
////   and stops silent; the deadline is cancelled by the `Begin` that leaves `Entering`.
//// - **A timer no family owns** (`unit_timer.of`) is a bug: the unit ends as an `Out.End` does.
//// - **A process dies**: the map's run ends ─▶ `MapLost` or `MapEnded` by its end kind; the player's
////   connection ends ─▶ `CharacterEnded`; the supervisor's stop ─▶ `MapEnded` and `Stop`, inside
////   `shutdown_ms`.
//// - **`MapLost` and `MapEnded` differ in what the connection does**: both carry the unit's
////   last report. `MapLost` is a map that died while the world stands, and the connection stays: it
////   saves the report's place and joins that place again (genesis_prime/connection/world
////   `save_answered`, `Rejoining`), so a new unit of a new map takes the player in. `MapEnded` is
////   the world's own end, and the connection ends with reason 8. A unit that has not begun
////   (`Entering`) sends neither: it stops silent, its host takes the end of its watch as `UnitLost`,
////   and the connection ends with reason 8, as it has no report to save and no unit to leave.
//// - **A map's end is told apart from the world's by its DOWN reason**: the shell gives the end of
////   a watch its kind (`step.EndKind`), `Stopped` for the reasons a supervisor asks for (`shutdown`,
////   `{shutdown, _}`) and `Crashed` for every other. An `Entered` unit whose map `Crashed` sends
////   `MapLost` and stops at once; one whose map was `Stopped` sends `MapEnded`. The world stops its
////   units before its maps (genesis_prime/root/server `add_world`), so a unit that has stopped has
////   already sent `MapEnded` when its map's late end comes, and that end is dropped (stage
////   `Stopped`). A unit that has left (`Ended`) when its map's run ends gives its `UnitEnded` at once.
//// - **Time** is the shell's: each step's `Now` is the clock's, or for a `TellStamped` the
////   player's script's reading of the stamp. The unit's draws come from `UnitStart.seed`, so
////   no reading of the script's seed is here.
//// - **Gaps**: the `TellMap` of a request that is no tell of the map is an error line, and nothing
////   is sent. The three ends the DOWN reason cannot tell apart are in `gaps()`. A map supervisor
////   that ends alone, its maps `Stopped`, ends its units' players with reason 8, as a world's end
////   does.

import genesis_prime/data/gap
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame
import genesis_prime/platform/step/step.{
  type ConnectionId, type Effect, type Now, type QuietServiceInput,
  type QuietServiceRule, type QuietServiceStep, Effects, Input, OwnEffect,
  OwnEvent, Send, Stop,
}
import genesis_prime/unit/entry
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/mail.{type Mail, type Outgoing}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/stage.{Entered, Entering}
import genesis_prime/unit/start.{type UnitLaunch}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import genesis_prime/unit/unit_timer
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// The watch on the unit's map's run, opened at `Started`.
pub const map_watch = step.WatchId(1)

/// The watch on the player's connection, opened at `Started`.
pub const character_watch = step.WatchId(2)

/// The timer that ends a unit still `Entering`. No family of the unit owns a negative id
/// (`unit_timer.of`).
pub const entry_deadline_timer = step.TimerId(-1)

/// What the unit's shell is started with: the unit as `entry.start` made it, the settings it
/// reads, the connection it sends to and the time a `Begin` may be awaited.
pub type Settings {
  Settings(
    unit_settings: UnitSettings,
    unit: unit_state.State,
    link: ConnectionId,
    entry_deadline_ms: Int,
  )
}

/// The process's state: its settings and the unit.
pub opaque type State {
  State(settings: Settings, unit: unit_state.State)
}

/// The settings for the unit `launch` describes: the unit from the character's start and the
/// map's placement (`entry.start`), or the fault that stops it from starting, which the
/// supervisor reports as a failed start (`UnitNotStarted`).
pub fn settings(
  launch launch: UnitLaunch,
  unit_settings unit_settings: UnitSettings,
  entry_deadline_ms entry_deadline_ms: Int,
) -> Result(Settings, entry.Fault) {
  use unit <- result.map(entry.start(
    start: launch.start,
    placement: launch.placement,
    unit_settings:,
  ))
  Settings(unit_settings:, unit:, link: launch.link, entry_deadline_ms:)
}

/// The rule's name in a recording's line of a unit's input (the shell field) and in the
/// supervisor that writes it. It is a fixed name, the one the rule's module had when the
/// recordings in `~/.genesis-prime/sittings` and the committed ones were made, so a move of the
/// module neither renames new lines nor strands old ones.
pub const rule_name = "genesis_prime/unit/process"

/// The rule of a unit's service shell, named by `rule_name`.
pub fn rule(
  settings settings: Settings,
) -> QuietServiceRule(Settings, State, Mail, Outgoing) {
  step.Rule(name: rule_name, settings:, new:, step:)
}

/// The unit `Entering`, before its first step.
pub fn new(settings settings: Settings) -> State {
  State(settings:, unit: settings.unit)
}

/// The unit the process holds, for a test that reads its stage and state.
pub fn unit_of(state state: State) -> unit_state.State {
  state.unit
}

/// The state and effects after one input of the shell: `Started` opens the two watches and the
/// entry deadline; a mail, a timer, a watch's end and the stop are taken as the diagram says.
pub fn step(
  state state: State,
  input input: QuietServiceInput(Mail),
) -> #(State, QuietServiceStep(Outgoing)) {
  let Input(now:, event:) = input
  let #(next, effects) = case event {
    OwnEvent(step.Started) -> #(state, started(state:))
    OwnEvent(step.Told(message:)) ->
      taking(
        state:,
        now:,
        input: input_of(mail: message, address: state.unit.address),
      )
    OwnEvent(step.ServiceTimerFired(timer:)) ->
      timer_fired(state:, now:, timer:)
    step.WatchEnded(watch:, end:) ->
      case watch == map_watch, watch == character_watch {
        True, _ -> map_watch_ended(state:, now:, end:)
        False, True -> taking(state:, now:, input: unit_input.CharacterEnded)
        False, False ->
          panic as "a unit watches only its map and its character: a watch that ended is neither"
      }
    step.Stopping(..) -> {
      let #(next, effects) = taking(state:, now:, input: unit_input.MapEnded)
      #(next, stopped(effects:))
    }
    OwnEvent(step.Asked(..))
    | OwnEvent(step.ServiceAnswered(..))
    | OwnEvent(step.CreatureNotStarted(..))
    | OwnEvent(step.UnitNotStarted(..))
    | OwnEvent(step.UnitStarted(..)) ->
      panic as "a unit makes no ask and starts nothing, so none of these comes to it"
  }
  #(next, Effects(effects))
}

/// The map's run ended, and its DOWN reason says how. An `Entered` unit whose map `Crashed` is
/// lost with it (`MapLost`, the connection stays); one whose map was `Stopped` ends as the
/// world's own end does (`MapEnded`). A unit in any other stage ends as it does when the map
/// ends: the world stops its units before its maps, so a unit that has stopped is dropped.
fn map_watch_ended(
  state state: State,
  now now: Now,
  end end: step.EndKind,
) -> #(State, List(Effect(step.ServiceEffect(Outgoing)))) {
  case state.unit.stage, end {
    Entered, step.Crashed -> taking(state:, now:, input: unit_input.MapLost)
    Entered, step.Stopped
    | Entering(..), _
    | stage.Ended, _
    | stage.Stopped, _
    -> taking(state:, now:, input: unit_input.MapEnded)
  }
}

fn started(state state: State) -> List(Effect(step.ServiceEffect(Outgoing))) {
  let unit = state.unit
  [
    step.Watch(
      watch: map_watch,
      target: step.Map(map: unit.map, incarnation: unit.incarnation),
    ),
    step.Watch(
      watch: character_watch,
      target: step.Connection(connection: state.settings.link),
    ),
    OwnEffect(step.StartServiceTimer(
      timer: entry_deadline_timer,
      after_ms: state.settings.entry_deadline_ms,
    )),
  ]
}

/// A timer: the entry deadline stops a unit that has not begun, silent and with an error line;
/// any other is a family's of the unit, or a bug that ends the unit as an `Out.End` does.
fn timer_fired(
  state state: State,
  now now: Now,
  timer timer: step.TimerId,
) -> #(State, List(Effect(step.ServiceEffect(Outgoing)))) {
  case timer {
    _ if timer == entry_deadline_timer ->
      case state.unit.stage {
        Entering(..) ->
          failing(
            state:,
            now:,
            text: "the unit was not begun within its entry deadline",
          )
        Entered | stage.Ended | stage.Stopped -> #(state, [])
      }
    _ ->
      case unit_timer.of(timer:) {
        Ok(family) ->
          taking(state:, now:, input: unit_input.TimerFired(timer: family))
        Error(Nil) ->
          failing(
            state:,
            now:,
            text: "a timer no family of the unit owns fired",
          )
      }
  }
}

fn failing(
  state state: State,
  now now: Now,
  text text: String,
) -> #(State, List(Effect(step.ServiceEffect(Outgoing)))) {
  let #(unit, outs) =
    take.failed(after: state.unit, outs: [out.End(text:, notice: None)])
  carried(state:, now:, unit:, held: [], outs:)
}

/// One input through the taker, then the after leaves of a unit that has not stopped (a unit
/// still `Entering` holds their writes for its burst), then the outs as effects.
fn taking(
  state state: State,
  now now: Now,
  input input: unit_input.Input,
) -> #(State, List(Effect(step.ServiceEffect(Outgoing)))) {
  let unit_settings = state.settings.unit_settings
  let held = entry.held(state: state.unit)
  let #(unit, outs) = take.take(state: state.unit, unit_settings:, now:, input:)
  let #(unit, settled) = case unit.stage {
    Entering(..) | Entered | stage.Ended -> {
      let #(settled, outs) = take.settled(state: unit, unit_settings:, now:)
      entry.holding(state: settled, outs:)
    }
    stage.Stopped -> #(unit, [])
  }
  carried(state:, now:, unit:, held:, outs: list.append(outs, settled))
}

/// The state with the unit after a step, and the step's outs as effects: the step that left
/// `Entering` sends its first run as `Entered` and cancels the entry deadline, and a unit that
/// stopped ends the process after its last message. `held` is what the unit held before the
/// step: the step that left `Entering` sends it after the burst.
fn carried(
  state state: State,
  now now: Now,
  unit unit: unit_state.State,
  held held: List(frame.Frame),
  outs outs: List(Out),
) -> #(State, List(Effect(step.ServiceEffect(Outgoing)))) {
  let burst = case state.unit.stage, unit.stage {
    Entering(..), Entered -> True
    Entering(..), Entering(..)
    | Entering(..), stage.Ended
    | Entering(..), stage.Stopped
    | Entered, _
    | stage.Ended, _
    | stage.Stopped, _
    -> False
  }
  let effects =
    effects_of(
      unit:,
      link: state.settings.link,
      stamp: now,
      burst:,
      held:,
      outs:,
    )
  let effects = case burst {
    True -> [
      OwnEffect(step.CancelServiceTimer(timer: entry_deadline_timer)),
      ..effects
    ]
    False -> effects
  }
  let effects = case unit.stage {
    stage.Stopped -> stopped(effects:)
    Entering(..) | Entered | stage.Ended -> effects
  }
  #(State(..state, unit:), effects)
}

fn stopped(
  effects effects: List(Effect(step.ServiceEffect(Outgoing))),
) -> List(Effect(step.ServiceEffect(Outgoing))) {
  case list.last(effects) {
    Ok(Stop) -> effects
    Ok(_) | Error(Nil) -> list.append(effects, [Stop])
  }
}

/// The input the taker takes a mail as, for the unit at `address`: a `StaySent` names the
/// address it was sent to.
pub fn input_of(
  mail mail: Mail,
  address address: UnitAddress,
) -> unit_input.Input {
  case mail {
    mail.FromHost(told: unit_message.FromLinkTold(message:)) ->
      unit_input.FromLink(message:)
    mail.FromHost(told: unit_message.IntentTold(intent:)) ->
      unit_input.Intended(intent:)
    mail.FromHost(told: unit_message.FromCharacterTold(message:)) ->
      unit_input.FromCharacter(message:)
    mail.StaySent(sent:) -> unit_input.Sent(address:, sent:)
    mail.TakenOut -> unit_input.Left
  }
}

/// The effects of the outs of one step of the unit, in order: a run of writes is one message to
/// the link, `Entered` when `burst` (the step is the one that left `Entering`) and it is the
/// step's first run, `Wrote` otherwise; `stamp` is the step's `Now`. The `held` frames of a
/// burst step are one `Wrote` right after the burst's run, so the link writes them after the
/// character's frames of the entry. A `TellMap` that is no tell of the map is an error line and
/// nothing is sent.
pub fn effects_of(
  unit unit: unit_state.State,
  link link: ConnectionId,
  stamp stamp: Now,
  burst burst: Bool,
  held held: List(frame.Frame),
  outs outs: List(Out),
) -> List(Effect(step.ServiceEffect(Outgoing))) {
  case burst {
    True -> {
      // The burst is one message: every frame the step writes, ahead of the step's other
      // effects, so the link writes what the character held right after the whole burst.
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
      list.flatten([
        in_runs(unit:, link:, stamp:, burst:, outs: writes),
        in_runs(
          unit:,
          link:,
          stamp:,
          burst: False,
          outs: list.map(held, fn(frame) { out.Write(frame:) }),
        ),
        in_runs(unit:, link:, stamp:, burst: False, outs: others),
      ])
    }
    False -> in_runs(unit:, link:, stamp:, burst:, outs:)
  }
}

fn in_runs(
  unit unit: unit_state.State,
  link link: ConnectionId,
  stamp stamp: Now,
  burst burst: Bool,
  outs outs: List(Out),
) -> List(Effect(step.ServiceEffect(Outgoing))) {
  let #(pending, done) =
    list.fold(outs, #(Pending(burst:, run: []), []), fn(so_far, each) {
      let #(pending, done) = so_far
      case each {
        out.Write(frame:) -> #(
          Pending(..pending, run: [frame, ..pending.run]),
          done,
        )
        out.ToCharacter(..)
        | out.TellMap(..)
        | out.TellMove(..)
        | out.StartTimer(..)
        | out.CancelTimer(..)
        | out.Log(..)
        | out.End(..) -> {
          let #(pending, done) = flushed(unit:, link:, stamp:, pending:, done:)
          #(
            pending,
            list.append(effect_of(unit:, link:, stamp:, out: each), done),
          )
        }
      }
    })
  let #(_, done) = flushed(unit:, link:, stamp:, pending:, done:)
  list.reverse(done)
}

/// The run of writes not yet sent, and whether the next run is the burst.
type Pending {
  Pending(burst: Bool, run: List(frame.Frame))
}

/// The run of writes as one message to the link, ahead of `done` (a reversed list).
fn flushed(
  unit unit: unit_state.State,
  link link: ConnectionId,
  stamp stamp: Now,
  pending pending: Pending,
  done done: List(Effect(step.ServiceEffect(Outgoing))),
) -> #(Pending, List(Effect(step.ServiceEffect(Outgoing)))) {
  case pending.run {
    [] -> #(pending, done)
    [_, ..] -> {
      let frames = list.reverse(pending.run)
      let mail = case pending.burst {
        True -> exchange.Entered(from: unit.address, frames:)
        False -> exchange.Wrote(from: unit.address, frames:)
      }
      #(Pending(burst: False, run: []), [
        OwnEffect(Send(
          to: step.Connection(connection: link),
          message: mail.ToLink(stamp:, mail:),
        )),
        ..done
      ])
    }
  }
}

/// The effects one out that is no write makes, reversed (at most one).
fn effect_of(
  unit unit: unit_state.State,
  link link: ConnectionId,
  stamp stamp: Now,
  out out: Out,
) -> List(Effect(step.ServiceEffect(Outgoing))) {
  case out {
    out.ToCharacter(message:) -> [
      OwnEffect(Send(
        to: step.Connection(connection: link),
        message: mail.ToCharacter(stamp:, from: unit.address, message:),
      )),
    ]
    out.TellMap(request:) ->
      case unit_tell.told_to_the_map(request:) {
        Ok(message) -> [
          OwnEffect(Send(
            to: step.Map(map: unit.map, incarnation: unit.incarnation),
            message: mail.ToMap(message:),
          )),
        ]
        Error(Nil) -> [
          logged(
            unit:,
            level: step.LogError,
            text: "the unit told its map a request that is not a tell of the map",
          ),
        ]
      }
    out.TellMove(to:, move:) -> [
      OwnEffect(Send(to: step.Unit(address: to), message: mail.ToUnit(move:))),
    ]
    out.StartTimer(timer:, after_ms:) -> [
      OwnEffect(step.StartServiceTimer(timer:, after_ms:)),
    ]
    out.CancelTimer(timer:) -> [OwnEffect(step.CancelServiceTimer(timer:))]
    out.Log(level:, text:) -> [logged(unit:, level:, text:)]
    out.Write(..) | out.End(..) ->
      panic as "a write is a run and the taker turned an end into its last message before the outs came here"
  }
}

fn logged(
  unit unit: unit_state.State,
  level level: step.LogLevel,
  text text: String,
) -> Effect(step.ServiceEffect(Outgoing)) {
  step.Log(step.LogLine(
    level:,
    text:,
    about: step.About(
      ..step.no_one,
      unit: Some(unit.address),
      map: Some(unit.map),
    ),
  ))
}

/// What the unit leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Server stop",
      missing: "a map that the map supervisor alone kills after its shutdown budget, with the world standing, ends as killed and is read as a crash: the unit tells its host the map was lost, the host makes one attempt to join the player to a map again, and if that join fails the connection ends with reason 8; the server never crashes",
    ),
    gap.Entry(
      area: "Server stop",
      missing: "a world supervisor that is itself killed ends its maps as killed, and each is read as a crash: the unit tells its host the map was lost, the host makes one attempt to join the player to a map again, and if that join fails the connection ends with reason 8; the server never crashes",
    ),
    gap.Entry(
      area: "Server stop",
      missing: "a map that crashes in the moment the world stops is read as a crash or as a stop by which end its unit sees first: a crash sends the host one attempt to join the player to a map again, which ends with reason 8 if it fails, and a stop ends the connection with reason 8 at once; the server never crashes",
    ),
  ]
}
