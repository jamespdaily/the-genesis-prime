//// A connection rule for the tests of the wire replay: it answers commands
//// with records that depend on nothing but the bytes it was sent and the
//// inputs it takes, so a recording of it written by hand holds the bytes the
//// rule writes again. A command is four bytes: a letter, one byte `n` and a
//// 16-bit number of milliseconds.
////
//// ```
//// 'E' n     write the record 'e' n       'T' n ms  start timer n, which fires after ms
//// 'X' n     cancel timer n               'W' n     watch n on Sessions
//// 'R' n     refuse: log a warning that names n, and stop
//// 'A' n ms  ask the directory (the request holds nothing, the answer holds
////           nothing), which has ms milliseconds; the commands after it wait for
////           the answer
//// 'F' n id  write one frame (genesis_prime/platform/socket/frame) of message id
////           `id` whose body is n as 64 bits
//// ```
////
//// Each record the rule writes is nine bytes: a letter and a 64-bit number.
////
//// ```
//// 'e' n   the answer to 'E' n          't' n   timer n fired
//// 'w' n   watch n ended
//// ```
////
//// The rule stops when the client closes, when the server stops and when it
//// takes an input it has no use for (a delivered message).

import genesis_prime/platform/socket/frame
import genesis_prime/platform/step/step.{
  type ConnectionEffect, type ConnectionInput, type ConnectionRule,
  type ConnectionStep, type Effect, Accepted, Answered, Ask, AskId, CancelTimer,
  Effects, EffectsThenAsk, Input, OwnEffect, OwnEvent, PeerClosed, Read,
  ReadFailed, Rule, Sessions, StartTimer, Stop, TimerFired, TimerId, Watch,
  WatchEnded, WatchId, Write, WriteFailed,
}
import gleam/int
import gleam/list
import support/connection_rule_support

/// The commands not yet run and the next ask's number.
pub type State {
  State(pending: BitArray, next_ask: Int)
}

/// The letters of the commands.
pub const echo_command = 0x45

pub const timer_command = 0x54

pub const cancel_command = 0x58

pub const watch_command = 0x57

pub const refuse_command = 0x52

pub const ask_command = 0x41

pub const frame_command = 0x46

/// The letters that start a record.
pub const echoed = 0x65

pub const timer_fired = 0x74

pub const watch_ended = 0x77

/// The bytes the rule writes for the command 'F' with `n` and message `id`.
pub fn framed(id id: Int, n n: Int) -> BitArray {
  frame.must_encode(message_id: id, body: <<n:64>>)
}

/// The text the rule logs when it refuses command `n`.
pub fn refusal(n: Int) -> String {
  "replay_rule refused command " <> int.to_string(n)
}

/// The rule as its shell runs it.
pub fn rule() -> ConnectionRule(Nil, State, Nil, Nil, Nil) {
  Rule(name: "replay_rule", settings: Nil, new:, step:)
}

/// The rule's first state.
pub fn new(_settings: Nil) -> State {
  State(pending: <<>>, next_ask: 1)
}

/// One input in, the new state and what the shell must do out.
pub fn step(
  state state: State,
  input input: ConnectionInput(Nil, Nil),
) -> #(State, ConnectionStep(Nil)) {
  let Input(now:, event:) = input
  case event {
    OwnEvent(Accepted(..)) -> #(state, Effects([]))
    OwnEvent(Read(bytes:)) ->
      run(State(..state, pending: <<state.pending:bits, bytes:bits>>), now, [])
    OwnEvent(Answered(..)) -> run(state, now, [])
    OwnEvent(TimerFired(timer: TimerId(n))) -> #(
      state,
      Effects([connection_rule_support.record(letter: timer_fired, number: n)]),
    )
    WatchEnded(watch: WatchId(n), ..) -> #(
      state,
      Effects([connection_rule_support.record(letter: watch_ended, number: n)]),
    )
    OwnEvent(PeerClosed) | step.Stopping(..) -> #(state, Effects([Stop]))
    OwnEvent(ReadFailed(..)) | OwnEvent(WriteFailed(..)) -> #(
      state,
      Effects([connection_rule_support.warn("the socket failed"), Stop]),
    )
    OwnEvent(step.Woken(..)) -> #(
      state,
      Effects([
        connection_rule_support.warn("an input the replay rule does not take"),
        Stop,
      ]),
    )
  }
}

/// Runs the commands the client has sent, in order; `effects` are the effects
/// so far, the last first. A refusal ends the run: the commands after it are
/// not run.
fn run(
  state: State,
  now: step.Now,
  effects: List(Effect(ConnectionEffect(Nil))),
) -> #(State, ConnectionStep(Nil)) {
  case state.pending {
    <<letter, n, _:16, rest:bytes>> if letter == refuse_command -> #(
      State(..state, pending: rest),
      Effects(
        list.reverse([Stop, connection_rule_support.warn(refusal(n)), ..effects]),
      ),
    )
    <<letter, _, milliseconds:16, rest:bytes>> if letter == ask_command -> #(
      State(pending: rest, next_ask: state.next_ask + 1),
      EffectsThenAsk(
        effects: list.reverse(effects),
        ask: Ask(
          ask: AskId(state.next_ask),
          request: Nil,
          deadline_ms: now.monotonic_ms + milliseconds,
        ),
      ),
    )
    <<letter, n, milliseconds:16, rest:bytes>> ->
      run(State(..state, pending: rest), now, [
        command(letter:, n:, milliseconds:),
        ..effects
      ])
    _ -> #(state, Effects(list.reverse(effects)))
  }
}

fn command(
  letter letter: Int,
  n n: Int,
  milliseconds milliseconds: Int,
) -> Effect(ConnectionEffect(Nil)) {
  case letter {
    _ if letter == echo_command ->
      connection_rule_support.record(letter: echoed, number: n)
    _ if letter == timer_command ->
      OwnEffect(StartTimer(TimerId(n), milliseconds))
    _ if letter == cancel_command -> OwnEffect(CancelTimer(TimerId(n)))
    _ if letter == watch_command -> Watch(WatchId(n), Sessions)
    _ if letter == frame_command ->
      OwnEffect(Write(framed(id: milliseconds, n:)))
    _ -> panic as "the test sent a letter the replay rule has no command for"
  }
}
