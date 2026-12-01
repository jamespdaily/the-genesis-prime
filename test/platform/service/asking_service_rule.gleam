//// A service rule that asks, for the tests of the service shell's asks: what it is
//// asked or told are commands, and it answers each `Ask` command with the outcome
//// of the ask it made. The shell's own record of what it took is the test's
//// observation (`service_ask_support.observed`).
////
//// ```
//// Ask(request, allow_ms)             one step: a `Send` to Sessions, then the ask; the outcome
////                                    is the reply to the caller (`Outcomed`)
//// AskThen(first, then, allow_ms)     as `Ask`, and when the first outcome comes, a second ask
////                                    of `then` in the step that takes it; the second outcome is
////                                    the reply
//// AskAfterStartingCreature(..)       the step starts a creature, then asks
//// Echo(n)                            reply `Plain(n)` at once
//// Note(n)                            nothing (a tell)
//// StartTimer(timer, after_ms)        start the timer and reply `Plain(timer)`
//// WatchAt(watch, target)             watch the address and reply `Plain(watch)`
//// ```
////
//// A rule started with an ask in its settings makes it in its `Started` step and
//// replies to no one for it. The ask's number is the rule's count of asks from 1.
//// Every input but an outcome gives the step no effect beyond its reply.

import genesis_prime/platform/step/step.{
  type Address, type CallerId, type CreatureStart, type Outcome,
  type ServiceInput, type ServiceStep, Ask as AskOf, AskId, Asked, Effects,
  EffectsThenAsk, OwnEffect, OwnEvent, Reply, Send, ServiceAnswered,
  ServiceTimerFired, Sessions, StartCreature, StartServiceTimer, Started, Stop,
  Stopping, Told, Watch, WatchEnded, WatchId,
}
import gleam/dict.{type Dict}
import gleam/option.{type Option, None, Some}
import support/gate_rule

/// What the rule asks, each naming the process it asks.
pub type Request {
  /// The gate, through the test's directory.
  OfGate(gate_rule.Message)
  /// Another service of this rule, through the test's directory.
  OfPeer(Message)
  /// A request the test's directory says no process runs at.
  Unreachable
  /// A request the test's directory says no reply came for in time.
  LookupGotNoReply
  /// A request the test's directory sends to a worker that never answers.
  ToAWorkerThatNeverAnswers
}

/// What comes back.
pub type Answer {
  FromGate(gate_rule.Answer)
  FromPeer(Outgoing)
}

/// What the rule is asked or told.
pub type Message {
  Ask(request: Request, allow_ms: Int)
  AskThen(first: Request, then: Request, allow_ms: Int)
  AskAfterStartingCreature(
    watch: Int,
    creature: CreatureStart,
    request: Request,
    allow_ms: Int,
  )
  Echo(Int)
  Note(Int)
  StartTimer(timer: Int, after_ms: Int)
  WatchAt(watch: Int, target: Address)
}

/// What the rule answers and sends with.
pub type Outgoing {
  Plain(Int)
  /// The outcome of the ask numbered `ask`.
  Outcomed(ask: Int, outcome: Outcome(Answer))
}

/// What an ask in flight owes: the caller to answer when it ends, if any, and
/// the second ask to make first.
pub type Owed {
  Owed(caller: Option(CallerId), then: Option(#(Request, Int)))
}

/// The ask the rule makes in its `Started` step, if any, the next ask's number
/// and the asks in flight.
pub type State {
  State(
    start_ask: Option(#(Request, Int)),
    next_ask: Int,
    owed: Dict(Int, Owed),
  )
}

/// The rule's settings: the ask of its `Started` step.
pub type Settings =
  Option(#(Request, Int))

pub fn new(start_ask: Settings) -> State {
  State(start_ask:, next_ask: 1, owed: dict.new())
}

/// One input in, the new state and what the shell must do.
pub fn step(
  state state: State,
  input input: ServiceInput(Message, Answer),
) -> #(State, ServiceStep(Request, Outgoing)) {
  let now = input.now.monotonic_ms
  case input.event {
    OwnEvent(Started) ->
      case state.start_ask {
        Some(#(request, allow_ms)) ->
          asking(
            state:,
            now:,
            effects: [],
            request:,
            allow_ms:,
            owed: Owed(caller: None, then: None),
          )
        None -> #(state, Effects([]))
      }
    OwnEvent(Asked(caller:, message:)) -> asked(state:, now:, caller:, message:)
    OwnEvent(ServiceAnswered(ask: AskId(number), outcome:)) ->
      answered(state:, now:, number:, outcome:)
    OwnEvent(Told(..))
    | OwnEvent(ServiceTimerFired(..))
    | OwnEvent(step.CreatureNotStarted(..))
    | OwnEvent(step.UnitNotStarted(..))
    | OwnEvent(step.UnitStarted(..))
    | WatchEnded(..) -> #(state, Effects([]))
    Stopping(..) -> #(state, Effects([Stop]))
  }
}

fn asked(
  state state: State,
  now now: Int,
  caller caller: CallerId,
  message message: Message,
) -> #(State, ServiceStep(Request, Outgoing)) {
  let owed = fn(then) { Owed(caller: Some(caller), then:) }
  case message {
    Ask(request:, allow_ms:) ->
      asking(state:, now:, effects: [], request:, allow_ms:, owed: owed(None))
    AskThen(first:, then:, allow_ms:) ->
      asking(
        state:,
        now:,
        effects: [],
        request: first,
        allow_ms:,
        owed: owed(Some(#(then, allow_ms))),
      )
    AskAfterStartingCreature(watch:, creature:, request:, allow_ms:) ->
      asking(
        state:,
        now:,
        effects: [OwnEffect(StartCreature(WatchId(watch), creature))],
        request:,
        allow_ms:,
        owed: owed(None),
      )
    Echo(n) -> #(state, Effects([OwnEffect(Reply(caller, Plain(n)))]))
    Note(..) -> #(state, Effects([OwnEffect(Reply(caller, Plain(0)))]))
    StartTimer(timer:, after_ms:) -> #(
      state,
      Effects([
        OwnEffect(StartServiceTimer(step.TimerId(timer), after_ms)),
        OwnEffect(Reply(caller, Plain(timer))),
      ]),
    )
    WatchAt(watch:, target:) -> #(
      state,
      Effects([
        Watch(WatchId(watch), target),
        OwnEffect(Reply(caller, Plain(watch))),
      ]),
    )
  }
}

/// A step that ends in an ask of `request`, which allows `allow_ms` from the
/// input's time, after `effects` and a send to Sessions that names the ask.
fn asking(
  state state: State,
  now now: Int,
  effects effects: List(step.Effect(step.ServiceEffect(Outgoing))),
  request request: Request,
  allow_ms allow_ms: Int,
  owed owed: Owed,
) -> #(State, ServiceStep(Request, Outgoing)) {
  let number = state.next_ask
  #(
    State(
      ..state,
      next_ask: number + 1,
      owed: dict.insert(state.owed, number, owed),
    ),
    EffectsThenAsk(
      effects: [OwnEffect(Send(Sessions, Plain(number))), ..effects],
      ask: AskOf(ask: AskId(number), request:, deadline_ms: now + allow_ms),
    ),
  )
}

fn answered(
  state state: State,
  now now: Int,
  number number: Int,
  outcome outcome: Outcome(Answer),
) -> #(State, ServiceStep(Request, Outgoing)) {
  let assert Ok(Owed(caller:, then:)) = dict.get(state.owed, number)
    as "the outcome is of an ask the rule made"
  let state = State(..state, owed: dict.delete(state.owed, number))
  case then, caller {
    Some(#(request, allow_ms)), _ ->
      asking(
        state:,
        now:,
        effects: [],
        request:,
        allow_ms:,
        owed: Owed(caller:, then: None),
      )
    None, Some(caller) -> #(
      state,
      Effects([OwnEffect(Reply(caller, Outcomed(ask: number, outcome:)))]),
    )
    None, None -> #(state, Effects([]))
  }
}
