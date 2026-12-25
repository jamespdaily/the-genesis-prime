//// A connection rule for the tests of what reaches a connection shell from
//// other processes and of the effects that name them: a delivered message, a
//// watch and its end, and a timer. The client's bytes are commands, and the
//// rule answers with a record of every input it takes, so a test reads what
//// the shell fed the rule and in which order.
////
//// A command is four bytes: a letter, one byte `n` and a 16-bit number of
//// milliseconds, used by a timer.
////
//// ```
//// 'W' n    watch n on Sessions            'T' n ms start timer n, which fires after ms
//// 'X' n    cancel timer n                 'P' n    write the record 'p' n
//// 'U' n    drop watch n                   'Y' n    tell Sessions (no answer)
//// 'C' n    tell connection n (no answer)
//// 'J' n    join the group of the character named "n"
//// 'L' n    leave the group of the character named "n"
//// 'V' n    tell the process watch n found, through the watch (no answer)
//// 'H' n    tell the zone channel of top zone n in run 1 of map 1 (no answer)
//// 'K' n    tell the creature of unit n, life 1, in run 1 of map 1 (no answer)
//// 'M' n    tell the unit of address number n (no answer)
//// 'I' n    tell the who index (no answer)
//// 'Z' n ms start timer n for no time, then timer n + 1 (the witness) for ms,
////          then cancel timer n, all in one step, so no machine's speed
////          decides whether timer n fired first
//// 'A' n ms ask the directory with ask n, which has ms before its deadline;
////          the commands before it in the read run first, and the bytes after
////          it wait for the ask's outcome
//// ```
////
//// Each record the rule writes is nine bytes: a letter and a 64-bit signed
//// number.
////
//// ```
//// 'c' id   the connection was accepted as connection id
//// 'w' n    the message n was delivered (0 gives no record and does nothing)
//// 'e' n    watch n ended
////          (a message -n also watches 1 to n on Sessions)
//// 't' n    timer n fired                  'p' n    the answer to 'P' n
//// 'r' n    ask n came back, with any outcome, and the step cancels timer n and,
////          for ask 2, starts timer 2 again with a minute to run
//// ```
////
//// The rule stops when the client closes or its socket fails, with a warning
//// for any failure but a closed socket, which the peer's close gives.

import genesis_prime/platform/address/map_id
import genesis_prime/platform/step/step.{
  type ConnectionEffect, type ConnectionInput, type ConnectionRule,
  type ConnectionStep, type Effect, Accepted, Ask, AskId, CancelTimer, Effects,
  EffectsThenAsk, Input, OwnEffect, OwnEvent, PeerClosed, Read, ReadFailed, Rule,
  Sessions, StartTimer, Stop, TimerFired, TimerId, Unwatch, Watch, WatchEnded,
  WatchId, Woken, WriteFailed,
}
import gleam/bool
import gleam/int
import gleam/list
import map/map_support
import support/connection_rule_support

/// The commands not yet run.
pub type State {
  State(pending: BitArray)
}

/// The letters of the commands.
pub const watch_command = 0x57

pub const timer_command = 0x54

/// Starts the timer whose id is the number's negative, which no rule's timer
/// may have.
pub const negative_timer_command = 0x4E

pub const cancel_command = 0x58

pub const pong_command = 0x50

pub const unwatch_command = 0x55

pub const tell_command = 0x59

pub const tell_connection_command = 0x43

/// Starts timer `n` for no time, then the witness timer, number `n` + 1, for the
/// milliseconds given, then cancels timer `n`, all in one step: the witness is
/// started after timer `n`, so it is never due before it, and no input comes
/// between the effects, so it is never taken before the cancel is carried out.
pub const start_witness_then_cancel_command = 0x5A

pub const ask_command = 0x41

pub const join_command = 0x4A

pub const leave_command = 0x4C

pub const tell_watched_command = 0x56

pub const tell_zone_command = 0x48

pub const tell_creature_command = 0x4B

pub const tell_who_index_command = 0x49

pub const tell_unit_command = 0x4D

/// Watches the unit at the address of number `n` (`map_support.address`).
pub const watch_unit_command = 0x5B

/// The letters that start a record.
pub const accepted = 0x63

pub const woken = 0x77

pub const watch_ended = 0x65

pub const timer_fired = 0x74

pub const pong = 0x70

pub const answered = 0x72

/// The ask whose outcome starts its timer again after cancelling it.
pub const restarting_ask = 2

/// The rule as its shell runs it; a delivered message is an `Int`, and an ask
/// is a `Nil` request the directory takes.
pub fn rule() -> ConnectionRule(Nil, State, Nil, Int, Nil) {
  Rule(name: "signalling_rule", settings: Nil, new:, step:)
}

/// The rule's first state.
pub fn new(_settings: Nil) -> State {
  State(pending: <<>>)
}

/// One input in, the new state and what the shell must do out.
pub fn step(
  state state: State,
  input input: ConnectionInput(Int, Nil),
) -> #(State, ConnectionStep(Nil)) {
  let Input(event:, now:) = input
  case event {
    OwnEvent(Accepted(connection: step.ConnectionId(id), ..)) -> #(
      state,
      Effects([connection_rule_support.record(letter: accepted, number: id)]),
    )
    OwnEvent(Read(bytes:)) ->
      run(
        state: State(pending: <<state.pending:bits, bytes:bits>>),
        effects: [],
        now_ms: now.monotonic_ms,
      )
    OwnEvent(Woken(message:)) -> #(state, Effects(woken_effects(message)))
    WatchEnded(watch: WatchId(n), ..) -> #(
      state,
      Effects([connection_rule_support.record(letter: watch_ended, number: n)]),
    )
    OwnEvent(TimerFired(timer: TimerId(n))) -> #(
      state,
      Effects([connection_rule_support.record(letter: timer_fired, number: n)]),
    )
    OwnEvent(PeerClosed) | step.Stopping(..) -> #(state, Effects([Stop]))
    OwnEvent(ReadFailed(failure: step.Closed))
    | OwnEvent(WriteFailed(failure: step.Closed)) -> #(state, Effects([Stop]))
    OwnEvent(ReadFailed(..)) | OwnEvent(WriteFailed(..)) -> #(
      state,
      Effects([connection_rule_support.warn("the socket failed"), Stop]),
    )
    OwnEvent(step.Answered(ask: AskId(n), ..)) -> #(
      state,
      Effects([
        connection_rule_support.record(letter: answered, number: n),
        OwnEffect(CancelTimer(TimerId(n))),
        ..restart(n)
      ]),
    )
  }
}

/// The effects that start timer `n` again with a minute to run, for the
/// restarting ask.
fn restart(n: Int) -> List(Effect(ConnectionEffect(Nil))) {
  case n == restarting_ask {
    True -> [OwnEffect(StartTimer(TimerId(n), 60_000))]
    False -> []
  }
}

/// What a delivered message does: the record of it, and, for a negative
/// message `-n`, the watches 1 to `n` on Sessions in that order after the
/// record, so a test can start watches from a message that waits in the
/// mailbox.
fn woken_effects(message: Int) -> List(Effect(ConnectionEffect(Nil))) {
  use <- bool.guard(when: message == 0, return: [])
  let watches = case message < 0 {
    True ->
      list.repeat(Nil, int.negate(message))
      |> list.index_map(fn(_, index) {
        command(letter: watch_command, n: index + 1, milliseconds: 0)
      })
    False -> []
  }
  [connection_rule_support.record(letter: woken, number: message), ..watches]
}

/// Runs the commands the client has sent, in order; `effects` are the effects
/// so far, the last first.
fn run(
  state state: State,
  effects effects: List(Effect(ConnectionEffect(Nil))),
  now_ms now_ms: Int,
) -> #(State, ConnectionStep(Nil)) {
  case state.pending {
    <<letter, n, milliseconds:16, rest:bytes>> if letter == ask_command -> #(
      State(pending: rest),
      EffectsThenAsk(
        list.reverse(effects),
        Ask(ask: AskId(n), request: Nil, deadline_ms: now_ms + milliseconds),
      ),
    )
    <<letter, n, milliseconds:16, rest:bytes>> ->
      run(
        state: State(pending: rest),
        effects: list.append(
          list.reverse(commands(letter:, n:, milliseconds:)),
          effects,
        ),
        now_ms:,
      )
    _ -> #(state, Effects(list.reverse(effects)))
  }
}

/// The effects of one command, in the order they are carried out.
fn commands(
  letter letter: Int,
  n n: Int,
  milliseconds milliseconds: Int,
) -> List(Effect(ConnectionEffect(Nil))) {
  case letter {
    _ if letter == start_witness_then_cancel_command -> [
      command(letter: timer_command, n:, milliseconds: 0),
      command(letter: timer_command, n: n + 1, milliseconds:),
      command(letter: cancel_command, n:, milliseconds: 0),
    ]
    _ -> [command(letter:, n:, milliseconds:)]
  }
}

fn command(
  letter letter: Int,
  n n: Int,
  milliseconds milliseconds: Int,
) -> Effect(ConnectionEffect(Nil)) {
  case letter {
    _ if letter == watch_command -> Watch(WatchId(n), Sessions)
    _ if letter == unwatch_command -> Unwatch(WatchId(n))
    _ if letter == watch_unit_command ->
      Watch(WatchId(n), step.Unit(address: map_support.address(number: n)))
    _ if letter == tell_who_index_command ->
      OwnEffect(step.Tell(to: step.WhoIndex, request: Nil))
    _ if letter == tell_connection_command ->
      OwnEffect(step.Tell(
        to: step.Connection(step.ConnectionId(n)),
        request: Nil,
      ))
    _ if letter == tell_command ->
      OwnEffect(step.Tell(to: Sessions, request: Nil))
    _ if letter == join_command ->
      OwnEffect(step.JoinGroup(step.CharacterNamed(int.to_string(n))))
    _ if letter == leave_command ->
      OwnEffect(step.LeaveGroup(step.CharacterNamed(int.to_string(n))))
    _ if letter == tell_watched_command ->
      OwnEffect(step.TellWatched(watch: WatchId(n), request: Nil))
    _ if letter == tell_zone_command ->
      OwnEffect(step.Tell(
        to: step.ZoneChannel(
          map: map_id.MapId(world_id: 1, instance: 0),
          incarnation: 1,
          top_zone_id: n,
        ),
        request: Nil,
      ))
    _ if letter == tell_unit_command ->
      OwnEffect(step.Tell(
        to: step.Unit(address: map_support.address(number: n)),
        request: Nil,
      ))
    _ if letter == tell_creature_command ->
      OwnEffect(step.Tell(
        to: step.Creature(
          map: map_id.MapId(world_id: 1, instance: 0),
          incarnation: 1,
          unit_id: n,
          life: 1,
        ),
        request: Nil,
      ))
    _ if letter == timer_command ->
      OwnEffect(StartTimer(TimerId(n), milliseconds))
    _ if letter == negative_timer_command ->
      OwnEffect(StartTimer(TimerId(-n), milliseconds))
    _ if letter == cancel_command -> OwnEffect(CancelTimer(TimerId(n)))
    _ if letter == pong_command ->
      connection_rule_support.record(letter: pong, number: n)
    _ -> panic as "the test sent a letter the signalling rule has no command for"
  }
}
