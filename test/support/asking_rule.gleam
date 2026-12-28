//// A connection rule for the tests of asks: the client's bytes are commands,
//// and the rule answers with a record of everything it takes, so a test reads
//// what the shell fed the rule and in which order.
////
//// A command is four bytes: a letter, one byte `n` and a 16-bit wait in
//// milliseconds, which is how long an ask has before its deadline.
////
//// ```
//// 'E' n   ask the gate to echo n        'W' n   ask the gate for key n
//// 'O' n   ask the gate to open key n    'I'     ask the gate to ignore the ask
//// 'C'     ask the gate to crash         'S' n   ask the store for "login-n"
//// 'P' n   no ask: write the pong 'p' n at once
//// 'Q' n   no ask: the step is `Stop` and then a write of 'q' n
//// 'B' n   the step is a write of the pong 'p' n and then an ask of the gate for key n
//// 'F' n   no ask: the step is a write of 'p' n, a write of 'q' n and then `Stop`
//// ```
////
//// Each record the rule writes is twelve bytes: a letter, the ask's number
//// (from 1), a code, one byte and a 64-bit signed millisecond reading.
////
//// ```
//// 'a' ask 0 0 deadline    an ask is made, written with the step's effects
//// 'r' ask code n now      the ask's outcome came back
//// 's' 0 0 0 deadline      the server is stopping
//// ```
////
//// The rule stops when the client closes and when the server stops.

import genesis_prime/platform/step/step.{
  type ConnectionEffect, type ConnectionInput, type ConnectionRule,
  type ConnectionStep, type Effect, type Outcome, Accepted, Answered, Ask, AskId,
  Effects, EffectsThenAsk, EndedBeforeAnswer, Input, NoAnswerInTime, NotRunning,
  OwnEffect, OwnEvent, PeerClosed, Read, ReadFailed, Rule, Stop, StoppedWaiting,
  Stopping, Write, WriteFailed,
}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import support/connection_rule_support
import support/gate_rule

/// What the rule asks, each naming the process it asks.
pub type Request {
  OfGate(gate_rule.Message)
  OfStore(store.Request)
}

/// What comes back, each the answer of the process asked.
pub type Answer {
  FromGate(gate_rule.Answer)
  FromStore(store.Answer)
}

/// The commands not yet run and the next ask's number.
pub type State {
  State(pending: BitArray, next_ask: Int)
}

/// The letters of the commands.
pub const echo_command = 0x45

pub const await_command = 0x57

pub const open_command = 0x4F

pub const ignore_command = 0x49

pub const crash_command = 0x43

pub const store_command = 0x53

pub const ping_command = 0x50

pub const stop_then_write_command = 0x51

pub const pong_then_ask_command = 0x42

pub const pongs_then_stop_command = 0x46

/// The letters that start a record.
pub const asked = 0x61

pub const outcome = 0x72

pub const stopping = 0x73

/// The code of a record whose outcome is each of these.
pub const code_echoed = 0

pub const code_not_running = 1

pub const code_no_answer_in_time = 2

pub const code_ended_before_answer = 3

pub const code_stopped_waiting = 4

pub const code_opened = 6

pub const code_account_found = 7

pub const code_no_such_account = 8

pub const code_unavailable = 9

/// The rule as its shell runs it.
pub fn rule() -> ConnectionRule(Nil, State, Request, Nil, Answer) {
  Rule(name: "asking_rule", settings: Nil, new:, step:)
}

/// The rule's first state.
pub fn new(_settings: Nil) -> State {
  State(pending: <<>>, next_ask: 1)
}

/// One input in, the new state and what the shell must do out.
pub fn step(
  state state: State,
  input input: ConnectionInput(Nil, Answer),
) -> #(State, ConnectionStep(Request)) {
  let Input(now:, event:) = input
  case event {
    OwnEvent(Accepted(..)) -> #(state, Effects([]))
    OwnEvent(Read(bytes:)) ->
      run(
        state: State(..state, pending: <<state.pending:bits, bytes:bits>>),
        now:,
        written: [],
      )
    OwnEvent(PeerClosed) -> #(state, Effects([Stop]))
    OwnEvent(ReadFailed(..)) | OwnEvent(WriteFailed(..)) -> #(
      state,
      Effects([connection_rule_support.warn("the socket failed"), Stop]),
    )
    OwnEvent(Answered(ask: AskId(number), outcome: result)) -> {
      let #(code, extra) = coded(result)
      run(state:, now:, written: [
        OwnEffect(
          Write(record(
            letter: outcome,
            number:,
            code:,
            extra:,
            milliseconds: now.monotonic_ms,
          )),
        ),
      ])
    }
    Stopping(deadline_ms:) -> #(
      state,
      Effects([
        OwnEffect(
          Write(record(
            letter: stopping,
            number: 0,
            code: 0,
            extra: 0,
            milliseconds: deadline_ms,
          )),
        ),
        Stop,
      ]),
    )
    OwnEvent(step.Woken(..))
    | step.WatchEnded(..)
    | OwnEvent(step.TimerFired(..)) -> #(
      state,
      Effects([
        connection_rule_support.warn("an input a connection does not take"),
        Stop,
      ]),
    )
  }
}

/// Runs the commands the client has sent, in order, until one asks: the step
/// then ends in that ask, and the commands after it wait in the state.
fn run(
  state state: State,
  now now: step.Now,
  written written: List(Effect(ConnectionEffect(Request))),
) -> #(State, ConnectionStep(Request)) {
  case state.pending {
    <<letter, n, wait:16, rest:bytes>> ->
      case letter {
        _ if letter == ping_command ->
          run(state: State(..state, pending: rest), now:, written: [
            OwnEffect(Write(<<0x70, n>>)),
            ..written
          ])
        _ if letter == pong_then_ask_command ->
          ask(
            state:,
            now:,
            written: [OwnEffect(Write(<<0x70, n>>)), ..written],
            rest:,
            request: OfGate(gate_rule.Await(n)),
            wait:,
          )
        _ if letter == pongs_then_stop_command -> #(
          State(..state, pending: rest),
          Effects(
            list.reverse([
              Stop,
              OwnEffect(Write(<<0x71, n>>)),
              OwnEffect(Write(<<0x70, n>>)),
              ..written
            ]),
          ),
        )
        _ if letter == stop_then_write_command -> #(
          State(..state, pending: rest),
          Effects(
            list.reverse([OwnEffect(Write(<<0x71, n>>)), Stop, ..written]),
          ),
        )
        _ ->
          case request_for(letter, n) {
            Ok(request) -> ask(state:, now:, written:, rest:, request:, wait:)
            Error(Nil) -> #(
              state,
              Effects(
                list.reverse([
                  Stop,
                  connection_rule_support.warn("an unknown command"),
                  ..written
                ]),
              ),
            )
          }
      }
    _ -> #(state, Effects(list.reverse(written)))
  }
}

/// The request a command's letter asks for, with its byte `n`.
fn request_for(letter: Int, n: Int) -> Result(Request, Nil) {
  case letter {
    _ if letter == echo_command -> Ok(OfGate(gate_rule.Echo(n)))
    _ if letter == await_command -> Ok(OfGate(gate_rule.Await(n)))
    _ if letter == open_command -> Ok(OfGate(gate_rule.Open(n)))
    _ if letter == ignore_command -> Ok(OfGate(gate_rule.Ignore))
    _ if letter == crash_command -> Ok(OfGate(gate_rule.Crash))
    _ if letter == store_command ->
      Ok(OfStore(store.Login(store.FindAccount("login-" <> int.to_string(n)))))
    _ -> Error(Nil)
  }
}

fn ask(
  state state: State,
  now now: step.Now,
  written written: List(Effect(ConnectionEffect(Request))),
  rest rest: BitArray,
  request request: Request,
  wait wait: Int,
) -> #(State, ConnectionStep(Request)) {
  let number = state.next_ask
  let deadline = now.monotonic_ms + wait
  #(
    State(pending: rest, next_ask: number + 1),
    EffectsThenAsk(
      effects: list.reverse([
        OwnEffect(
          Write(record(
            letter: asked,
            number:,
            code: 0,
            extra: 0,
            milliseconds: deadline,
          )),
        ),
        ..written
      ]),
      ask: Ask(ask: AskId(number), request:, deadline_ms: deadline),
    ),
  )
}

/// An outcome's code and its byte.
fn coded(result: Outcome(Answer)) -> #(Int, Int) {
  case result {
    step.Answer(FromGate(gate_rule.Echoed(n))) -> #(code_echoed, n)
    step.Answer(FromGate(gate_rule.Opened(key:))) -> #(code_opened, key)
    step.Answer(FromStore(store.ForLogin(store.AccountFound(account:)))) -> {
      let store.AccountId(id) = account.account_id
      #(code_account_found, id % 256)
    }
    step.Answer(FromStore(store.ForLogin(store.NoSuchAccount))) -> #(
      code_no_such_account,
      0,
    )
    step.Answer(FromStore(store.Unavailable)) -> #(code_unavailable, 0)
    step.Answer(FromStore(store.ForSelect(..)))
    | step.Answer(FromStore(store.ForWorld(..)))
    | step.Answer(FromStore(store.ForMove(..)))
    | step.Answer(FromStore(store.ForItems(..)))
    | step.Answer(FromStore(store.ForSchematics(..)))
    | step.Answer(FromStore(store.ForAccountItems(..)))
    | step.Answer(FromStore(store.ForTaxiNodes(..)))
    | step.Answer(FromStore(store.ForTradeskills(..)))
    | step.Answer(FromStore(store.ForTalents(..)))
    | step.Answer(FromStore(store.ForGridCraft(..)))
    | step.Answer(FromStore(store.ForAchievements(..)))
    | step.Answer(FromStore(store.ForPathMissions(..)))
    | step.Answer(FromStore(store.ForTitles(..)))
    | step.Answer(FromStore(store.ForBind(..)))
    | step.Answer(FromStore(store.ForFriendships(..)))
    | step.Answer(FromStore(store.ForNeighbours(..)))
    | step.Answer(FromStore(store.ForMail(..)))
    | step.Answer(FromStore(store.ForMarket(..)))
    | step.Answer(FromStore(store.ForAuctionHouse(..)))
    | step.Answer(FromStore(store.ForSupport(..)))
    | step.Answer(FromStore(store.ForKeySets(..)))
    | step.Answer(FromStore(store.ForOwnStatus(..)))
    | step.Answer(FromStore(store.ForAccountFriends(..)))
    | step.Answer(FromStore(store.ForChat(..)))
    | step.Answer(FromStore(store.ForInfo(..)))
    | step.Answer(FromStore(store.ForResidence(..)))
    | step.Answer(FromStore(store.ForHomes(..)))
    | step.Answer(FromStore(store.ForDecor(..)))
    | step.Answer(FromStore(store.ForGuilds(..))) ->
      panic as "the asking rule asks for accounts only"
    NotRunning -> #(code_not_running, 0)
    NoAnswerInTime -> #(code_no_answer_in_time, 0)
    EndedBeforeAnswer -> #(code_ended_before_answer, 0)
    StoppedWaiting -> #(code_stopped_waiting, 0)
  }
}

fn record(
  letter letter: Int,
  number number: Int,
  code code: Int,
  extra extra: Int,
  milliseconds milliseconds: Int,
) -> BitArray {
  <<letter, number, code, extra, milliseconds:64>>
}
