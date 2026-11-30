//// The unit as a process of its own (the Design of #1483, 4 and 5): the rule of a service shell
//// (genesis_prime/service/shell) that owns one player's unit for one stay, from the map's start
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
////  WatchEnded(map's run)      ─▶ take(MapEnded)         WatchEnded(connection) ─▶ take(CharacterEnded)
////  Stopping                   ─▶ take(MapEnded), then Stop: the supervisor's stop is the world's end
//// outs ─▶ Write*  ─▶ Send(Connection(link), ToLink(stamp, Wrote | Entered))   one message per run
////         ToCharacter ─▶ Send(Connection(link), ToCharacter(stamp, m))
////         TellMap ─▶ Send(Map(map, incarnation), ToMap(m))    TellMove ─▶ Send(Unit(to), ToUnit(move))
////         StartTimer / CancelTimer ─▶ StartServiceTimer / CancelServiceTimer    Log ─▶ Log
//// ```
////
//// - **Order**: a step's outs go in the order the step made them, so `[Write f1, ToCharacter m,
////   Write f2]` is `Wrote([f1])`, `ToCharacter(m)`, `Wrote([f2])` and the character's reply to
////   `m` is written after f1 and before f2 (`unit_host.carried` is the nested form).
//// - **The first run of writes of a `Begin` is `Entered`**, never a `Wrote`: the link drops a
////   `Wrote` until it holds the unit, so the client would get no 0xAD (the link's `Entered` arm,
////   genesis_prime/game/link). The standing spells that follow in the same step are in the run.
//// - **The after leaves** run after each input of a unit that goes on: the casts whose
////   persistence stopped holding end, each creature is told what the casts hold on it, the
////   sight is rechecked (`take` `settled`), in that order.
//// - **A unit's last message is the last thing it sends**: the taker's terminal message
////   (`UnitEnded`, `MapEnded`, `UnitFailed`) is followed by `Stop`, once, and only by a unit that
////   has begun. A unit that has not begun stops silent, and its host takes the end of its watch
////   as the unit's loss. Every input after the last message is dropped (stage `Stopped`).
//// - **A deadline passes**: a unit still `Entering` when the entry deadline fires logs an error
////   and stops silent; the deadline is cancelled by the `Begin` that leaves `Entering`.
//// - **A timer no family owns** (`unit_timer.of`) is a bug: the unit ends as an `Out.End` does.
//// - **A process dies**: the map's run ends ─▶ `MapEnded`; the player's connection ends ─▶
////   `CharacterEnded`; the supervisor's stop ─▶ `MapEnded` and `Stop`, inside `shutdown_ms`.
//// - **Time** is the shell's: each step's `Now` is the clock's, or for a `TellStamped` the
////   player's script's reading of the stamp. The unit's draws come from `UnitStart.seed`, so
////   no reading of the script's seed is here (D13).
//// - **Gaps**: the `TellMap` of a request that is no tell of the map ends the unit as an
////   `Out.End` does, with the error logged.

import genesis_prime/step.{
  type ConnectionId, type Effect, type Now, type QuietServiceInput,
  type QuietServiceRule, type QuietServiceStep,
}
import genesis_prime/unit/entry
import genesis_prime/unit/mail.{type Mail, type Outgoing}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/start.{type UnitLaunch}
import genesis_prime/unit/state as unit_state
import genesis_prime/world_map/unit_address.{type UnitAddress}

/// The watch on the unit's map's run, opened at `Started`.
pub const map_watch = step.WatchId(1)

/// The watch on the player's connection, opened at `Started`.
pub const character_watch = step.WatchId(2)

/// The timer that ends a unit still `Entering` (D8). No family of the unit owns a negative id
/// (`unit_timer.of`).
pub const entry_deadline_timer = step.TimerId(-1)

/// What the unit's shell is started with: the unit as `entry.start` made it, the rules it
/// reads, the connection it sends to and the time a `Begin` may be awaited.
pub type Settings {
  Settings(
    rules: UnitRules,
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
  launch _launch: UnitLaunch,
  rules _rules: UnitRules,
  entry_deadline_ms _entry_deadline_ms: Int,
) -> Result(Settings, entry.Fault) {
  panic as "shape: the settings are entry.start of the launch"
}

/// The rule of a unit's service shell, named by this module.
pub fn rule(
  settings _settings: Settings,
) -> QuietServiceRule(Settings, State, Mail, Outgoing) {
  panic as "shape: the rule is new and step"
}

/// The unit `Entering`, before its first step.
pub fn new(settings settings: Settings) -> State {
  State(settings:, unit: settings.unit)
}

/// The state and effects after one input of the shell: `Started` opens the two watches and the
/// entry deadline; a mail, a timer, a watch's end and the stop are taken as the diagram says.
pub fn step(
  state _state: State,
  input _input: QuietServiceInput(Mail),
) -> #(State, QuietServiceStep(Outgoing)) {
  panic as "shape: each input is the taker's input, then the after leaves, then the outs' effects"
}

/// The input the taker takes a mail as, for the unit at `address`: a `StaySent` names the
/// address it was sent to.
pub fn input_of(
  mail _mail: Mail,
  address _address: UnitAddress,
) -> unit_message.Input {
  panic as "shape: each mail is the input of its kind"
}

/// The effects of the outs of one step of the unit, in order: a run of writes is one message to
/// the link, `Entered` when `burst` (the step is the one that left `Entering`) and it is the
/// step's first run, `Wrote` otherwise; `stamp` is the step's `Now`. A `TellMap` that is no tell
/// of the map is an error line and ends the unit.
pub fn effects_of(
  unit _unit: unit_state.State,
  link _link: ConnectionId,
  stamp _stamp: Now,
  burst _burst: Bool,
  outs _outs: List(Out),
) -> List(Effect(step.ServiceEffect(Outgoing))) {
  panic as "shape: the outs of a step are carried in the order they were made"
}

/// The unit the process holds, for a test that reads its stage and state.
pub fn unit_of(state state: State) -> unit_state.State {
  state.unit
}
