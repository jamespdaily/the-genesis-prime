//// The replay's table (tools/wire_replay): the one process that holds
//// what a replay's shells and its client share. For each recorded connection
//// it holds the recorded inputs its script has still to give a `Now` to, how
//// many it has given, whether its script has been handed out and the process
//// of its shell; it also holds the timers the shells have started. A shell asks
//// it for the `Now` of each input it takes, the client asks it how far a shell
//// is, waits for a shell to take an input or to start a timer, and fires the
//// timer: they share nothing else, and the table answers each in the order it
//// is asked.
////
//// - **A connection's states.** A connection's entry is one of four: not handed
////   out (its script is still to be asked for), handed out (its shell has not
////   asked for a `Now`), running (its shell has, and it holds the shell's
////   process), and failed (its shell took an input that matches no recorded
////   one; it holds the mismatch and the count taken before it).
//// - **A `Now`.** `take` matches an input the shell took with the next
////   recorded input by kind: another kind than the recording's next is an
////   ordering mismatch, an input after the last recorded one is an unrecorded
////   input, and either is kept against the connection, so the client sees it
////   however late it asks. A read of `n` bytes takes the `Now` of the recorded
////   read line its last byte falls in, and the line counts as taken once its
////   last byte has been; reads that are parts of one line leave the line's bytes
////   taken so far (`PartlyRead`).
//// - **A wait.** The client's wait for a count of taken inputs or a started
////   timer is a message the table answers when it can: at once, or when the
////   shell takes the input or starts the timer. The client bounds the wait
////   itself; a waiter whose client has given up is answered into a mailbox
////   nobody reads. A timer's start goes to the oldest wait for it, and is kept
////   only when no wait is there, so the one start is delivered once.
//// - **Several shells of one player.** The connection's own shell is shell 0;
////   `player` hands a script to another, numbered from 1. An input a peer
////   caused (`caused`) is a stamped take: it takes the sender's time, matches
////   no recorded line and counts none. Work in flight is a count of messages
////   sent (`dispatched`) and not yet taken, and of the steps each other shell
////   has begun and not finished (`finished`); `await_quiet` answers when both
////   are zero. The connection's own shell is counted from its first `finished`, so one that
////   never calls it holds nothing back. Timers are kept by connection, shell and number; a wait for a
////   number two shells have started fails the connection (`TimerShared`). A line that
////   names the unit's shell (`Recorded.shell`) is taken by any shell of the player but the
////   connection's own (`OtherShell`), and the timer it fires is one a shell other than the
////   connection's started. For a line with no shell's name the first shell to take a delivered
////   message or the end of a watch owns that kind, for the recorded line holds no value that
////   tells shells apart; a take by another fails (`Ambiguous`). The connection's shell for its
////   end is the first to take an input.
//// - **An early input.** Where the recording holds a read before anything another shell of the
////   player sent the connection had shown (`Prepared.early_inputs`), nothing the work of the line
////   before it sent had reached the connection. So from the take of the input before it to the take
////   of the read the table holds each `dispatched` of another shell of the player, which waits
////   before it sends, and `await_quiet` answers at once, so the client sends the read. The
////   take of the read lets the held shells go on, the oldest first. A shell that has begun no step
////   is not held: its `dispatched` is its own start's, which the process that starts it calls.
//// - **A table that ends.** The client's calls watch the table's process: a
////   table that ends (its supervisor starts another that knows no connection)
////   answers no call, and the client's call says so (`TableEnded`) instead of
////   exiting. The shells' calls, `take`, `dispatched`, `next_read` and `handout`, exit with
////   the table's end, which ends their connection.

import genesis_prime/platform/recording/wire_recording.{type Input}
import genesis_prime/platform/seed.{type Seed}
import genesis_prime/platform/socket/script.{type Elapsed}
import genesis_prime/platform/step/step.{type Now}
import gleam/bit_array
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/erlang/reference.{type Reference}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result
import gleam/set.{type Set}

/// One recorded input of a connection: the line it is on (the header is line 0), the `Now` it
/// carried and, for a line a shell of the player other than the connection's own took, that
/// shell's name (`None` for a line without one: the connection's, or any shell's in a
/// recording made before the unit wrote lines).
pub type Recorded {
  Recorded(line: Int, input: Input, at: Now, shell: Option(String))
}

/// A connection as the table is loaded with it: its file's name, its accept
/// ordinal, its seed, its recorded inputs in order, the lines of the inputs it took before
/// what its player's other shells had under way reached it, and the line its closing line is on.
pub type Prepared {
  Prepared(
    name: String,
    ordinal: Int,
    seed: Seed,
    inputs: List(Recorded),
    early_inputs: Set(Int),
    closing_line: Int,
  )
}

/// What the table gave a script that asked for its connection.
pub type HandedOut {
  HandedOut(name: String, ordinal: Int, seed: Seed)
}

/// What the table gave a second shell of a player that asked for a script:
/// the connection it joins, the player's seed and the shell's number (the
/// connection's own shell is 0, the others count from 1 as they are handed out).
pub type Player {
  Player(name: String, seed: Seed, shell: Int)
}

/// Why an input the shell took matches no recorded input.
pub type Mismatch {
  /// The shell took an input after the last recorded one; `line` is the
  /// recording's closing line.
  Unrecorded(line: Int)
  /// The shell took an input of another kind than the next recorded one,
  /// which is on `line`.
  OutOfOrder(line: Int, expected: Input, taken: Input)
  /// A second shell of the player took an input of a kind whose recorded line
  /// holds no value (a delivered message, the end of a watch) that another
  /// shell took before it: the recording does not say which shell the next
  /// line belongs to. `line` is the recorded line, and `taken` the input.
  Ambiguous(line: Int, taken: Input)
  /// Two shells of the player have each started the timer the recording's line
  /// fires, and the line does not say which.
  TimerShared(timer: Int)
  /// The connection's own shell took an input whose recorded line names another shell of the
  /// player (the unit's): `line` is the recorded line, and `taken` the input.
  OtherShell(line: Int, taken: Input)
}

/// A sentence that says why an input matches no recorded one, for the log of the
/// shell that ends because of it.
pub fn describe(mismatch mismatch: Mismatch) -> String {
  case mismatch {
    Unrecorded(line:) ->
      "no input is recorded after the last one, before line "
      <> int.to_string(line)
    OutOfOrder(line:, ..) ->
      "the next recorded input is another kind: it is on line "
      <> int.to_string(line)
    Ambiguous(line:, ..) ->
      "two shells take inputs of the kind of line "
      <> int.to_string(line)
      <> ", and the line does not say which of them took it"
    TimerShared(timer:) ->
      "two shells started timer "
      <> int.to_string(timer)
      <> " and the recorded line does not say which fires"
    OtherShell(line:, ..) ->
      "the connection's own shell took an input, and line "
      <> int.to_string(line)
      <> " is recorded for another shell of the player"
  }
}

/// A timer a shell started: where its firing is sent, and the reference of the
/// start, which tells it from a stale firing.
pub type Started {
  Started(subject: Subject(Elapsed), reference: Reference)
}

/// Why a call of the client got no answer.
pub type Unanswered {
  /// The table did not answer in time.
  NotInTime
  /// The table's process ended before it answered.
  TableEnded
}

/// Why a wait for the shell to take inputs ended.
pub type Waited {
  /// The shell took an input that matches no recorded one.
  Mismatched(mismatch: Mismatch)
  /// The shell had not taken that many inputs in time; `taken` is how many it
  /// had.
  TimedOut(taken: Int)
  /// The table's process ended.
  WaitedTableEnded
}

/// What the table is told. Only this module makes one, through its functions.
pub opaque type Command {
  Load(connections: List(Prepared), reply: Subject(Nil))
  Handout(reply: Subject(Result(HandedOut, Nil)))
  PlayerOf(ordinal: Int, reply: Subject(Result(Player, Nil)))
  Take(
    connection: String,
    shell: Int,
    pid: Pid,
    taking: Input,
    reply: Subject(Result(Now, Mismatch)),
  )
  Caused(connection: String, shell: Int, pid: Pid)
  Dispatched(connection: String, shell: Int, reply: Subject(Nil))
  Finished(connection: String, shell: Int, pid: Pid)
  AwaitQuiet(connection: String, reply: Subject(Result(Nil, Mismatch)))
  NextRead(connection: String, reply: Subject(Option(Int)))
  Taken(connection: String, reply: Subject(Int))
  AwaitTaken(
    connection: String,
    inputs: Int,
    reply: Subject(Result(Nil, Mismatch)),
  )
  AwaitHandedOut(connection: String, reply: Subject(Nil))
  TimerStarted(connection: String, shell: Int, timer: Int, started: Started)
  TimerCancelled(
    connection: String,
    shell: Int,
    timer: Int,
    reference: Reference,
  )
  AwaitTimer(
    connection: String,
    timer: Int,
    owner: TimerOwner,
    reply: Subject(Result(Started, Nil)),
  )
  ShellOf(connection: String, reply: Subject(Option(Pid)))
  ShellsOf(connection: String, reply: Subject(List(Pid)))
  FailureOf(connection: String, reply: Subject(Option(Mismatch)))
}

/// What a recording says of a connection, which no state of its entry changes.
type Plan {
  Plan(
    name: String,
    ordinal: Int,
    seed: Seed,
    early_inputs: Set(Int),
    closing_line: Int,
    last_input_at: Option(Now),
  )
}

/// The recorded inputs the shell has still to take.
type Pending {
  /// None of the first of these has been taken.
  Untouched(inputs: List(Recorded))
  /// `first` is a read of which `have` bytes, fewer than it holds, have been
  /// taken.
  PartlyRead(have: Int, first: Recorded, later: List(Recorded))
}

/// A wait of the client for the shell to take `inputs` inputs.
type TakenWaiter {
  TakenWaiter(inputs: Int, reply: Subject(Result(Nil, Mismatch)))
}

/// What a second shell of a player has started and finished: the steps it has
/// begun (its clock called, for an input unstamped or stamped) and the steps
/// whose effects are done.
type Counts {
  Counts(started: Int, done: Int)
}

/// What the shells of one connection's player have in common: the second shells
/// handed out (by their numbers), the messages sent between shells and not yet
/// taken, the shells held before they send one (the newest first), the clients
/// that wait for all of it to end, every process that has
/// called the table for this connection, and which shell took the first
/// delivered message and the first end of a watch (kinds whose recorded line
/// holds no value).
type Work {
  Work(
    shells: Dict(Int, Counts),
    next_shell: Int,
    in_flight: Int,
    held: List(Subject(Nil)),
    quiet_waiting: List(Subject(Result(Nil, Mismatch))),
    pids: List(Pid),
    woken_by: Option(Int),
    watch_ended_by: Option(Int),
  )
}

/// How far a connection's shell is through its recorded inputs: what it has
/// still to take, how many it has taken, who waits for it to take more, and
/// the work of the player's other shells.
type Progress {
  Progress(pending: Pending, taken: Int, waiting: List(TakenWaiter), work: Work)
}

/// One connection of the loaded session, in the state its shell has brought it
/// to.
type Entry {
  /// Loaded; its script is still to be handed out, and clients wait for that.
  NotHanded(
    plan: Plan,
    progress: Progress,
    waiting_for_hand_out: List(Subject(Nil)),
  )
  /// Its script is handed out; its shell has not asked for a `Now`.
  HandedOutNotRunning(plan: Plan, progress: Progress)
  /// Its first shell has asked for a `Now`.
  Running(plan: Plan, shell: Pid, progress: Progress)
  /// A shell took an input that matches no recorded one: `progress.taken`
  /// inputs matched before it.
  Failed(plan: Plan, shell: Pid, mismatch: Mismatch, progress: Progress)
}

/// Which shells' start of a timer a line that fires it is for: any shell's (a line with no
/// shell's name, which holds no value that tells the shells apart), or the unit's shells' (a
/// line that names the unit's shell: the connection's own timers are not its).
pub type TimerOwner {
  AnyShell
  UnitShells
}

/// Whether a timer started by the shell numbered `shell` (0 for the connection's own) is one a
/// line of `owner` fires.
fn fires(owner: TimerOwner, shell: Int) -> Bool {
  case owner {
    AnyShell -> True
    UnitShells -> shell > 0
  }
}

/// A timer wait of the client.
type TimerWaiter {
  TimerWaiter(
    connection: String,
    timer: Int,
    owner: TimerOwner,
    reply: Subject(Result(Started, Nil)),
  )
}

type State {
  State(
    connections: Dict(String, Entry),
    to_hand_out: List(String),
    timers: Dict(#(String, Int, Int), Started),
    timer_waiters: List(TimerWaiter),
  )
}

/// The table, named, as a child of the replay's supervisor.
pub fn supervised(name name: Name(Command)) -> ChildSpecification(Nil) {
  supervision.worker(fn() {
    actor.new(
      State(
        connections: dict.new(),
        to_hand_out: [],
        timers: dict.new(),
        timer_waiters: [],
      ),
    )
    |> actor.on_message(handle)
    |> actor.named(name)
    |> actor.start
  })
  |> supervision.map_data(fn(_subject) { Nil })
}

/// Loads the recorded connections, which the table then hands out in the order
/// of their ordinals. The call waits up to `within_ms`, as every call below that
/// takes it does: the table answers at once, so only a table that has ended or
/// is stuck is waited for that long.
pub fn load(
  table table: Subject(Command),
  connections connections: List(Prepared),
  within_ms within_ms: Int,
) -> Nil {
  actor.call(table, waiting: within_ms, sending: fn(reply) {
    Load(connections:, reply:)
  })
}

/// The next connection's script to hand out, or `Error(Nil)` when each has been.
/// A shell calls it, and exits with the table.
pub fn handout(
  table table: Subject(Command),
  within_ms within_ms: Int,
) -> Result(HandedOut, Nil) {
  actor.call(table, waiting: within_ms, sending: Handout)
}

/// The script of another shell of the player whose connection has the accept
/// ordinal: `Error(Nil)` until that connection's script has been handed out,
/// and for an ordinal no connection has. The shell is counted in the work
/// that the client waits for (`await_quiet`).
pub fn player(
  table table: Subject(Command),
  ordinal ordinal: Int,
  within_ms within_ms: Int,
) -> Result(Player, Nil) {
  actor.call(table, waiting: within_ms, sending: fn(reply) {
    PlayerOf(ordinal:, reply:)
  })
}

/// The `Now` of an input the calling shell (`shell`, 0 for the connection's own)
/// took, which counts the input as taken; or why it matches no recorded input.
pub fn take(
  table table: Subject(Command),
  connection connection: String,
  shell shell: Int,
  taking taking: Input,
  within_ms within_ms: Int,
) -> Result(Now, Mismatch) {
  actor.call(table, waiting: within_ms, sending: fn(reply) {
    Take(connection:, shell:, pid: process.self(), taking:, reply:)
  })
}

/// The calling shell takes an input a peer shell of its player caused, at the
/// time the peer stamped: the message in flight is taken and the shell's step
/// begins. No recorded input is matched or counted.
pub fn caused(
  table table: Subject(Command),
  connection connection: String,
  shell shell: Int,
) -> Nil {
  process.send(table, Caused(connection:, shell:, pid: process.self()))
}

/// The calling shell (`shell`, 0 for the connection's own) is about to send a peer shell of its
/// player a message. Another shell than the connection's that has begun a step waits here while the
/// recording's next line is an early input.
pub fn dispatched(
  table table: Subject(Command),
  connection connection: String,
  shell shell: Int,
  within_ms within_ms: Int,
) -> Nil {
  actor.call(table, waiting: within_ms, sending: fn(reply) {
    Dispatched(connection:, shell:, reply:)
  })
}

/// The calling shell's step has carried out its effects.
pub fn finished(
  table table: Subject(Command),
  connection connection: String,
  shell shell: Int,
) -> Nil {
  process.send(table, Finished(connection:, shell:, pid: process.self()))
}

/// Waits up to `within_ms` until no message between the connection's shells is
/// in flight and every second shell handed out has finished each step it began.
/// A connection with no second shell is quiet at once, and so is one whose next
/// line is an early input, which does not wait for that work; one whose shell took an
/// input that matches no recorded one answers with that mismatch, since the
/// wait would otherwise never end.
pub fn await_quiet(
  table table: Subject(Command),
  connection connection: String,
  within_ms within_ms: Int,
) -> Result(Result(Nil, Mismatch), Unanswered) {
  ask(table, within_ms, fn(reply) { AwaitQuiet(connection:, reply:) })
}

/// The byte count of the next recorded read line not yet taken, or `None`.
pub fn next_read(
  table table: Subject(Command),
  connection connection: String,
  within_ms within_ms: Int,
) -> Option(Int) {
  actor.call(table, waiting: within_ms, sending: fn(reply) {
    NextRead(connection:, reply:)
  })
}

/// Sends the table a command and waits up to `within_ms` for the answer,
/// ending the wait at once when the table's process ends: a client's call.
fn ask(
  table: Subject(Command),
  within_ms: Int,
  make: fn(Subject(answer)) -> Command,
) -> Result(answer, Unanswered) {
  case process.subject_owner(table) {
    Error(Nil) -> Error(TableEnded)
    Ok(pid) -> {
      let reply = process.new_subject()
      let monitor = process.monitor(pid)
      process.send(table, make(reply))
      let heard =
        process.new_selector()
        |> process.select_map(reply, Replied)
        |> process.select_specific_monitor(monitor, fn(_down) { Gone })
        |> process.selector_receive(within: within_ms)
      process.demonitor_process(monitor)
      case heard {
        Ok(Replied(answer)) -> Ok(answer)
        Ok(Gone) -> Error(TableEnded)
        Error(Nil) -> Error(NotInTime)
      }
    }
  }
}

/// What a client's wait hears: the table's answer, or the table's end.
type Heard(answer) {
  Replied(answer: answer)
  Gone
}

/// How many recorded inputs the connection's shell has taken.
pub fn taken(
  table table: Subject(Command),
  connection connection: String,
  within_ms within_ms: Int,
) -> Result(Int, Unanswered) {
  ask(table, within_ms, fn(reply) { Taken(connection:, reply:) })
}

/// Waits up to `within_ms` until the connection's shell has taken `inputs`
/// recorded inputs.
pub fn await_taken(
  table table: Subject(Command),
  connection connection: String,
  inputs inputs: Int,
  within_ms within_ms: Int,
) -> Result(Nil, Waited) {
  case
    ask(table, within_ms, fn(reply) { AwaitTaken(connection:, inputs:, reply:) })
  {
    Ok(Ok(Nil)) -> Ok(Nil)
    Ok(Error(mismatch)) -> Error(Mismatched(mismatch:))
    Error(TableEnded) -> Error(WaitedTableEnded)
    Error(NotInTime) ->
      case taken(table:, connection:, within_ms:) {
        Ok(taken) -> Error(TimedOut(taken:))
        Error(NotInTime) | Error(TableEnded) -> Error(WaitedTableEnded)
      }
  }
}

/// Waits up to `within_ms` until the connection's script has been handed out.
pub fn await_handed_out(
  table table: Subject(Command),
  connection connection: String,
  within_ms within_ms: Int,
) -> Result(Nil, Unanswered) {
  ask(table, within_ms, fn(reply) { AwaitHandedOut(connection:, reply:) })
}

/// Tells the table the connection's own shell started a timer, which a firing
/// is sent to.
pub fn timer_started(
  table table: Subject(Command),
  connection connection: String,
  timer timer: Int,
  started started: Started,
) -> Nil {
  timer_started_by(table:, connection:, shell: 0, timer:, started:)
}

/// Tells the table the shell numbered `shell` started a timer.
pub fn timer_started_by(
  table table: Subject(Command),
  connection connection: String,
  shell shell: Int,
  timer timer: Int,
  started started: Started,
) -> Nil {
  process.send(table, TimerStarted(connection:, shell:, timer:, started:))
}

/// Tells the table the connection's own shell cancelled the timer it started
/// with `reference`.
pub fn timer_cancelled(
  table table: Subject(Command),
  connection connection: String,
  timer timer: Int,
  reference reference: Reference,
) -> Nil {
  timer_cancelled_by(table:, connection:, shell: 0, timer:, reference:)
}

/// Tells the table the shell numbered `shell` cancelled the timer it started
/// with `reference`; another shell's start of the same timer stays.
pub fn timer_cancelled_by(
  table table: Subject(Command),
  connection connection: String,
  shell shell: Int,
  timer timer: Int,
  reference reference: Reference,
) -> Nil {
  process.send(table, TimerCancelled(connection:, shell:, timer:, reference:))
}

/// Waits up to `within_ms` until a shell of the connection has started the
/// timer. The start is delivered once. When two shells have each started the
/// timer and neither is cancelled, the recording does not say which one a line
/// fires: the connection then holds the failure `TimerShared` (`failure_of`) and
/// the wait ends as `NotInTime`.
pub fn await_timer(
  table table: Subject(Command),
  connection connection: String,
  timer timer: Int,
  within_ms within_ms: Int,
) -> Result(Started, Unanswered) {
  awaiting_timer(table:, connection:, timer:, owner: AnyShell, within_ms:)
}

/// As `await_timer`, for a line that names the unit's shell: only a timer started by a shell
/// of the player other than the connection's own is the one it fires, so a timer of the
/// connection's with the same number is no collision.
pub fn await_unit_timer(
  table table: Subject(Command),
  connection connection: String,
  timer timer: Int,
  within_ms within_ms: Int,
) -> Result(Started, Unanswered) {
  awaiting_timer(table:, connection:, timer:, owner: UnitShells, within_ms:)
}

fn awaiting_timer(
  table table: Subject(Command),
  connection connection: String,
  timer timer: Int,
  owner owner: TimerOwner,
  within_ms within_ms: Int,
) -> Result(Started, Unanswered) {
  case
    ask(table, within_ms, fn(reply) {
      AwaitTimer(connection:, timer:, owner:, reply:)
    })
  {
    Ok(Ok(started)) -> Ok(started)
    Ok(Error(Nil)) -> Error(NotInTime)
    Error(unanswered) -> Error(unanswered)
  }
}

/// The process of the connection's shell, once it has asked for a `Now`.
pub fn shell_of(
  table table: Subject(Command),
  connection connection: String,
  within_ms within_ms: Int,
) -> Result(Option(Pid), Unanswered) {
  ask(table, within_ms, fn(reply) { ShellOf(connection:, reply:) })
}

/// The processes that have called the table as a shell of the connection, in
/// the order of their first call, so a log line of any of them is the
/// connection's.
pub fn shells_of(
  table table: Subject(Command),
  connection connection: String,
  within_ms within_ms: Int,
) -> Result(List(Pid), Unanswered) {
  ask(table, within_ms, fn(reply) { ShellsOf(connection:, reply:) })
}

/// The mismatch the connection's shell met, if it met one.
pub fn failure_of(
  table table: Subject(Command),
  connection connection: String,
  within_ms within_ms: Int,
) -> Result(Option(Mismatch), Unanswered) {
  ask(table, within_ms, fn(reply) { FailureOf(connection:, reply:) })
}

fn handle(state: State, command: Command) -> actor.Next(State, Command) {
  case command {
    Load(connections:, reply:) -> {
      process.send(reply, Nil)
      let sorted =
        list.sort(connections, fn(a, b) { int.compare(a.ordinal, b.ordinal) })
      actor.continue(
        State(
          ..state,
          connections: dict.from_list(
            list.map(sorted, fn(prepared) {
              #(prepared.name, entry_of(prepared))
            }),
          ),
          to_hand_out: list.map(sorted, fn(prepared) { prepared.name }),
        ),
      )
    }
    Handout(reply:) ->
      case state.to_hand_out {
        [] -> {
          process.send(reply, Error(Nil))
          actor.continue(state)
        }
        [name, ..rest] -> {
          let entry = entry_named(state, name)
          let assert NotHanded(plan:, progress:, waiting_for_hand_out:) = entry
            as "a connection to hand out has not been handed out"
          process.send(
            reply,
            Ok(HandedOut(name:, ordinal: plan.ordinal, seed: plan.seed)),
          )
          list.each(waiting_for_hand_out, process.send(_, Nil))
          actor.continue(
            State(
              ..state,
              to_hand_out: rest,
              connections: dict.insert(
                state.connections,
                name,
                HandedOutNotRunning(plan:, progress:),
              ),
            ),
          )
        }
      }
    PlayerOf(ordinal:, reply:) -> {
      let found =
        list.find(dict.values(state.connections), fn(entry) {
          plan_of(entry).ordinal == ordinal && handed_out(entry)
        })
      case found {
        Error(Nil) -> {
          process.send(reply, Error(Nil))
          actor.continue(state)
        }
        Ok(entry) -> {
          let plan = plan_of(entry)
          let progress = progress_of(entry)
          let shell = progress.work.next_shell
          let work =
            Work(
              ..progress.work,
              next_shell: shell + 1,
              shells: dict.insert(
                progress.work.shells,
                shell,
                Counts(started: 0, done: 0),
              ),
            )
          process.send(
            reply,
            Ok(Player(name: plan.name, seed: plan.seed, shell:)),
          )
          actor.continue(
            State(
              ..state,
              connections: dict.insert(
                state.connections,
                plan.name,
                with_progress(entry, Progress(..progress, work:)),
              ),
            ),
          )
        }
      }
    }
    Take(connection:, shell:, pid:, taking:, reply:) ->
      with_entry(state, connection, answer_take(
        _,
        shell:,
        pid:,
        taking:,
        reply:,
      ))
    Caused(connection:, shell:, pid:) ->
      with_entry(state, connection, fn(entry) {
        change_work(entry, fn(work) {
          Work(
            ..noted(work, pid),
            in_flight: work.in_flight - 1,
            shells: began(work.shells, shell),
          )
        })
        |> answer_quiet_waiters
      })
    Dispatched(connection:, shell:, reply:) ->
      with_entry(state, connection, fn(entry) {
        let entry =
          change_work(entry, fn(work) {
            Work(..work, in_flight: work.in_flight + 1)
          })
        case early_input_comes_next(entry) && has_begun(entry, shell) {
          True ->
            change_work(entry, fn(work) {
              Work(..work, held: [reply, ..work.held])
            })
          False -> {
            process.send(reply, Nil)
            entry
          }
        }
      })
    Finished(connection:, shell:, pid:) ->
      with_entry(state, connection, fn(entry) {
        change_work(entry, fn(work) {
          Work(..noted(work, pid), shells: ended(work.shells, shell))
        })
        |> answer_quiet_waiters
      })
    AwaitQuiet(connection:, reply:) ->
      with_entry(state, connection, await_quiet_by(_, reply:))
    NextRead(connection:, reply:) ->
      with_entry(state, connection, fn(entry) {
        process.send(reply, next_read_of(entry))
        entry
      })
    Taken(connection:, reply:) ->
      with_entry(state, connection, fn(entry) {
        process.send(reply, taken_by(entry))
        entry
      })
    AwaitTaken(connection:, inputs:, reply:) ->
      with_entry(state, connection, await_taken_by(_, inputs:, reply:))
    AwaitHandedOut(connection:, reply:) ->
      with_entry(state, connection, fn(entry) {
        case entry {
          NotHanded(waiting_for_hand_out:, ..) ->
            NotHanded(..entry, waiting_for_hand_out: [
              reply,
              ..waiting_for_hand_out
            ])
          HandedOutNotRunning(..) | Running(..) | Failed(..) -> {
            process.send(reply, Nil)
            entry
          }
        }
      })
    TimerStarted(connection:, shell:, timer:, started:) -> {
      let #(waiting, others) =
        list.partition(state.timer_waiters, fn(waiter) {
          waiter.connection == connection
          && waiter.timer == timer
          && fires(waiter.owner, shell)
        })
      // The oldest wait is the last of those kept newest first.
      case list.reverse(waiting) {
        [oldest, ..newer] -> {
          process.send(oldest.reply, Ok(started))
          actor.continue(
            State(
              ..state,
              timer_waiters: list.append(list.reverse(newer), others),
            ),
          )
        }
        [] ->
          actor.continue(
            State(
              ..state,
              timers: dict.insert(
                state.timers,
                #(connection, shell, timer),
                started,
              ),
            ),
          )
      }
    }
    TimerCancelled(connection:, shell:, timer:, reference:) ->
      case dict.get(state.timers, #(connection, shell, timer)) {
        Ok(Started(reference: current, ..)) if current == reference ->
          actor.continue(
            State(
              ..state,
              timers: dict.delete(state.timers, #(connection, shell, timer)),
            ),
          )
        Ok(Started(..)) | Error(Nil) -> actor.continue(state)
      }
    AwaitTimer(connection:, timer:, owner:, reply:) ->
      case
        list.filter(dict.to_list(state.timers), fn(start) {
          let #(#(started_connection, shell, started_timer), _started) = start
          started_connection == connection
          && started_timer == timer
          && fires(owner, shell)
        })
      {
        [#(key, started)] -> {
          process.send(reply, Ok(started))
          actor.continue(State(..state, timers: dict.delete(state.timers, key)))
        }
        [] ->
          actor.continue(
            State(..state, timer_waiters: [
              TimerWaiter(connection:, timer:, owner:, reply:),
              ..state.timer_waiters
            ]),
          )
        [_, _, ..] -> {
          process.send(reply, Error(Nil))
          with_entry(state, connection, fn(entry) {
            fail_with(entry, TimerShared(timer:))
          })
        }
      }
    ShellOf(connection:, reply:) ->
      with_entry(state, connection, fn(entry) {
        process.send(reply, shell_in(entry))
        entry
      })
    ShellsOf(connection:, reply:) ->
      with_entry(state, connection, fn(entry) {
        process.send(reply, list.reverse(progress_of(entry).work.pids))
        entry
      })
    FailureOf(connection:, reply:) ->
      with_entry(state, connection, fn(entry) {
        process.send(reply, mismatch_in(entry))
        entry
      })
  }
}

fn entry_named(state: State, connection: String) -> Entry {
  let assert Ok(entry) = dict.get(state.connections, connection)
    as "a call names a connection of the loaded session"
  entry
}

fn with_entry(
  state: State,
  connection: String,
  change: fn(Entry) -> Entry,
) -> actor.Next(State, Command) {
  let entry = entry_named(state, connection)
  actor.continue(
    State(
      ..state,
      connections: dict.insert(state.connections, connection, change(entry)),
    ),
  )
}

fn entry_of(prepared: Prepared) -> Entry {
  NotHanded(
    plan: Plan(
      name: prepared.name,
      ordinal: prepared.ordinal,
      seed: prepared.seed,
      early_inputs: prepared.early_inputs,
      closing_line: prepared.closing_line,
      last_input_at: option.from_result(
        list.last(list.map(prepared.inputs, fn(recorded) { recorded.at })),
      ),
    ),
    progress: Progress(
      pending: Untouched(inputs: prepared.inputs),
      taken: 0,
      waiting: [],
      work: Work(
        shells: dict.new(),
        next_shell: 1,
        in_flight: 0,
        held: [],
        quiet_waiting: [],
        pids: [],
        woken_by: None,
        watch_ended_by: None,
      ),
    ),
    waiting_for_hand_out: [],
  )
}

fn plan_of(entry: Entry) -> Plan {
  case entry {
    NotHanded(plan:, ..)
    | HandedOutNotRunning(plan:, ..)
    | Running(plan:, ..)
    | Failed(plan:, ..) -> plan
  }
}

fn progress_of(entry: Entry) -> Progress {
  case entry {
    NotHanded(progress:, ..)
    | HandedOutNotRunning(progress:, ..)
    | Running(progress:, ..)
    | Failed(progress:, ..) -> progress
  }
}

fn with_progress(entry: Entry, progress: Progress) -> Entry {
  case entry {
    NotHanded(..) -> NotHanded(..entry, progress:)
    HandedOutNotRunning(..) -> HandedOutNotRunning(..entry, progress:)
    Running(..) -> Running(..entry, progress:)
    Failed(..) -> Failed(..entry, progress:)
  }
}

fn change_work(entry: Entry, change: fn(Work) -> Work) -> Entry {
  let progress = progress_of(entry)
  with_progress(entry, Progress(..progress, work: change(progress.work)))
}

fn handed_out(entry: Entry) -> Bool {
  case entry {
    NotHanded(..) -> False
    HandedOutNotRunning(..) | Running(..) | Failed(..) -> True
  }
}

/// The entry after a client's wait for quiet: answered at once when the
/// connection is quiet or has failed, else kept until it is.
fn await_quiet_by(
  entry entry: Entry,
  reply reply: Subject(Result(Nil, Mismatch)),
) -> Entry {
  let progress = progress_of(entry)
  case entry {
    Failed(mismatch:, ..) -> {
      process.send(reply, Error(mismatch))
      entry
    }
    NotHanded(..) | HandedOutNotRunning(..) | Running(..) ->
      case quiet(progress.work) || early_input_comes_next(entry) {
        True -> {
          process.send(reply, Ok(Nil))
          entry
        }
        False ->
          with_progress(
            entry,
            Progress(
              ..progress,
              work: Work(..progress.work, quiet_waiting: [
                reply,
                ..progress.work.quiet_waiting
              ]),
            ),
          )
      }
  }
}

/// The entry with its quiet waiters answered when the connection is quiet.
fn answer_quiet_waiters(entry: Entry) -> Entry {
  let progress = progress_of(entry)
  case quiet(progress.work) {
    True -> {
      list.each(progress.work.quiet_waiting, process.send(_, Ok(Nil)))
      with_progress(
        entry,
        Progress(..progress, work: Work(..progress.work, quiet_waiting: [])),
      )
    }
    False -> entry
  }
}

/// Whether the next input is an early one, not yet taken whole. A failed connection takes no more lines.
fn early_input_comes_next(entry: Entry) -> Bool {
  let lines = plan_of(entry).early_inputs
  case entry, progress_of(entry).pending {
    Failed(..), _ | _, Untouched(inputs: []) -> False
    _, Untouched(inputs: [next, ..]) | _, PartlyRead(first: next, ..) ->
      set.contains(lines, next.line)
  }
}

/// Whether the shell is another than the connection's and has begun a step.
fn has_begun(entry: Entry, shell: Int) -> Bool {
  shell > 0
  && case dict.get(progress_of(entry).work.shells, shell) {
    Ok(counts) -> counts.started > 0
    Error(Nil) -> False
  }
}

/// The entry with its held shells let go on, the oldest first, unless an early input is still to
/// be taken.
fn release_held(entry: Entry) -> Entry {
  use <- bool.guard(when: early_input_comes_next(entry), return: entry)
  list.each(list.reverse(progress_of(entry).work.held), process.send(_, Nil))
  change_work(entry, fn(work) { Work(..work, held: []) })
}

/// True when no message between the player's shells is in flight and every
/// second shell has finished each step it began.
fn quiet(work: Work) -> Bool {
  work.in_flight == 0
  && list.all(dict.values(work.shells), fn(counts) {
    counts.started == counts.done
  })
}

/// The work with `pid` among the processes that call the table for the
/// connection.
fn noted(work: Work, pid: Pid) -> Work {
  use <- bool.guard(when: list.contains(work.pids, pid), return: work)
  Work(..work, pids: [pid, ..work.pids])
}

/// The shells with one step begun by `shell`; a shell that was not handed out
/// as a second shell is not counted.
fn began(shells: Dict(Int, Counts), shell: Int) -> Dict(Int, Counts) {
  case dict.get(shells, shell) {
    Ok(counts) ->
      dict.insert(shells, shell, Counts(..counts, started: counts.started + 1))
    Error(Nil) -> shells
  }
}

fn ended(shells: Dict(Int, Counts), shell: Int) -> Dict(Int, Counts) {
  case dict.get(shells, shell) {
    Ok(counts) ->
      dict.insert(shells, shell, Counts(..counts, done: counts.done + 1))
    // The connection's own shell is counted once it calls finished: the step it ends was
    // begun before it was counted.
    Error(Nil) if shell == 0 ->
      dict.insert(shells, shell, Counts(started: 1, done: 1))
    Error(Nil) -> shells
  }
}

fn taken_by(entry: Entry) -> Int {
  case entry {
    NotHanded(progress:, ..)
    | HandedOutNotRunning(progress:, ..)
    | Running(progress:, ..) -> progress.taken
    Failed(progress:, ..) -> progress.taken
  }
}

fn shell_in(entry: Entry) -> Option(Pid) {
  case entry {
    NotHanded(..) | HandedOutNotRunning(..) -> None
    Running(shell:, ..) | Failed(shell:, ..) -> Some(shell)
  }
}

fn mismatch_in(entry: Entry) -> Option(Mismatch) {
  case entry {
    NotHanded(..) | HandedOutNotRunning(..) | Running(..) -> None
    Failed(mismatch:, ..) -> Some(mismatch)
  }
}

fn next_read_of(entry: Entry) -> Option(Int) {
  case entry {
    NotHanded(progress:, ..)
    | HandedOutNotRunning(progress:, ..)
    | Running(progress:, ..) ->
      case progress.pending {
        Untouched(inputs:) -> next_read_in(inputs)
        PartlyRead(first:, later:, ..) -> next_read_in([first, ..later])
      }
    Failed(..) -> None
  }
}

fn next_read_in(pending: List(Recorded)) -> Option(Int) {
  case pending {
    [] -> None
    [Recorded(input: wire_recording.Read(bytes:), ..), ..] ->
      Some(bit_array.byte_size(bytes))
    [_, ..rest] -> next_read_in(rest)
  }
}

/// Answers a client's wait for `inputs` taken: at once when the shell has taken
/// them or has met a mismatch, else when it does.
fn await_taken_by(
  entry entry: Entry,
  inputs inputs: Int,
  reply reply: Subject(Result(Nil, Mismatch)),
) -> Entry {
  case entry {
    Failed(progress:, mismatch:, ..) -> {
      case progress.taken >= inputs {
        True -> process.send(reply, Ok(Nil))
        False -> process.send(reply, Error(mismatch))
      }
      entry
    }
    NotHanded(progress:, ..) ->
      NotHanded(..entry, progress: waiting_for(progress:, inputs:, reply:))
    HandedOutNotRunning(progress:, ..) ->
      HandedOutNotRunning(
        ..entry,
        progress: waiting_for(progress:, inputs:, reply:),
      )
    Running(progress:, ..) ->
      Running(..entry, progress: waiting_for(progress:, inputs:, reply:))
  }
}

fn waiting_for(
  progress progress: Progress,
  inputs inputs: Int,
  reply reply: Subject(Result(Nil, Mismatch)),
) -> Progress {
  case progress.taken >= inputs {
    True -> {
      process.send(reply, Ok(Nil))
      progress
    }
    False ->
      Progress(..progress, waiting: [
        TakenWaiter(inputs:, reply:),
        ..progress.waiting
      ])
  }
}

/// The entry failed by `mismatch`, as when a shell took an input that matches
/// no recorded one; an entry whose shell has taken nothing has no failure to
/// keep and stays.
fn fail_with(entry: Entry, mismatch: Mismatch) -> Entry {
  case entry {
    Running(plan:, shell:, progress:) -> {
      list.each(progress.waiting, fn(waiter) {
        process.send(waiter.reply, Error(mismatch))
      })
      list.each(progress.work.quiet_waiting, process.send(_, Error(mismatch)))
      Failed(
        plan:,
        shell:,
        mismatch:,
        progress: Progress(
          ..progress,
          waiting: [],
          work: Work(..progress.work, quiet_waiting: []),
        ),
      )
      |> release_held
    }
    NotHanded(..) | HandedOutNotRunning(..) | Failed(..) -> entry
  }
}

/// Gives the shell the `Now` of the input it took, or the mismatch that ended
/// its inputs, and answers the waiters the change reaches. The entry's shell is
/// the first that took an input, which a later taker does not replace.
fn answer_take(
  entry entry: Entry,
  shell shell: Int,
  pid pid: Pid,
  taking taking: Input,
  reply reply: Subject(Result(Now, Mismatch)),
) -> Entry {
  case entry {
    Failed(mismatch:, ..) -> {
      process.send(reply, Error(mismatch))
      entry
    }
    NotHanded(..) ->
      panic as "a shell asks for a Now only after its script was handed out"
    HandedOutNotRunning(plan:, progress:) | Running(plan:, progress:, ..) -> {
      let first = case entry {
        Running(shell: first, ..) -> first
        NotHanded(..) | HandedOutNotRunning(..) | Failed(..) -> pid
      }
      let work =
        Work(
          ..noted(progress.work, pid),
          shells: began(progress.work.shells, shell),
        )
      let progress = Progress(..progress, work:)
      case take_input(plan:, progress:, shell:, taking:) {
        Ok(#(progress, now)) -> {
          process.send(reply, Ok(now))
          Running(plan:, shell: first, progress: notify_taken(progress))
          |> release_held
        }
        Error(mismatch) -> {
          process.send(reply, Error(mismatch))
          fail_with(Running(plan:, shell: first, progress:), mismatch)
        }
      }
    }
  }
}

/// Matches an input the shell took with the next recorded one: the progress
/// with that input taken, and its `Now`.
fn take_input(
  plan plan: Plan,
  progress progress: Progress,
  shell shell: Int,
  taking taking: Input,
) -> Result(#(Progress, Now), Mismatch) {
  case progress.pending {
    // The connection's end ends the watch its unit's shell holds on it, an input
    // after the last the recording holds, with the time the connection ended at.
    Untouched(inputs: []) if shell > 0 && taking == wire_recording.WatchEnded ->
      case plan.last_input_at {
        Some(at) -> Ok(#(progress, at))
        None -> Error(Unrecorded(line: plan.closing_line))
      }
    Untouched(inputs: []) -> Error(Unrecorded(line: plan.closing_line))
    Untouched(inputs: [first, ..later]) ->
      match_input(plan:, progress:, shell:, first:, later:, have: 0, taking:)
    PartlyRead(have:, first:, later:) ->
      match_input(plan:, progress:, shell:, first:, later:, have:, taking:)
  }
}

fn match_input(
  plan plan: Plan,
  progress progress: Progress,
  shell shell: Int,
  first first: Recorded,
  later later: List(Recorded),
  have have: Int,
  taking taking: Input,
) -> Result(#(Progress, Now), Mismatch) {
  case first.input, taking {
    wire_recording.Read(bytes: recorded), wire_recording.Read(bytes: arrived) ->
      take_read(
        plan:,
        progress:,
        first:,
        size: bit_array.byte_size(recorded),
        later:,
        have: have + bit_array.byte_size(arrived),
        taking:,
      )
    recorded, _ ->
      case wire_recording.same_kind(recorded, taking) {
        True ->
          case first.shell, shell {
            // A line that names the unit's shell is the unit's whichever of the player's
            // other shells took it, and never the connection's own.
            Some(_), 0 -> Error(OtherShell(line: first.line, taken: taking))
            Some(_), _ -> Ok(#(taken_line(progress:, later:), first.at))
            None, _ ->
              case owned_by(progress.work, taking, shell) {
                Ok(work) ->
                  Ok(#(
                    Progress(..taken_line(progress:, later:), work:),
                    first.at,
                  ))
                Error(Nil) -> Error(Ambiguous(line: first.line, taken: taking))
              }
          }
        False ->
          Error(OutOfOrder(line: first.line, expected: recorded, taken: taking))
      }
  }
}

/// The progress with the line the shell has just taken counted, `later` being the lines after it.
fn taken_line(
  progress progress: Progress,
  later later: List(Recorded),
) -> Progress {
  Progress(
    ..progress,
    pending: Untouched(inputs: later),
    taken: progress.taken + 1,
  )
}

/// The work with `shell` as the owner of the kind of `taking` when that kind's
/// recorded line holds no value (a delivered message, the end of a watch): the
/// first shell to take one owns the kind, and a take by another is `Error(Nil)`.
/// Every other kind is told apart by its value, so any shell may take it.
fn owned_by(work: Work, taking: Input, shell: Int) -> Result(Work, Nil) {
  case taking {
    wire_recording.Woken ->
      claimed(work.woken_by, shell)
      |> result.map(fn(owner) { Work(..work, woken_by: Some(owner)) })
    wire_recording.WatchEnded ->
      claimed(work.watch_ended_by, shell)
      |> result.map(fn(owner) { Work(..work, watch_ended_by: Some(owner)) })
    wire_recording.Accepted
    | wire_recording.Read(..)
    | wire_recording.Answered(..)
    | wire_recording.TimerFired(..)
    | wire_recording.PeerClosed
    | wire_recording.ReadFailed
    | wire_recording.WriteFailed
    | wire_recording.Stopping -> Ok(work)
  }
}

fn claimed(owner: Option(Int), shell: Int) -> Result(Int, Nil) {
  case owner {
    None -> Ok(shell)
    Some(owner) if owner == shell -> Ok(owner)
    Some(_) -> Error(Nil)
  }
}

/// Takes bytes of the recorded reads: each recorded read line is taken once its
/// last byte has been, and the `Now` is that of the line the last byte falls in.
/// Bytes beyond the recorded read lines match no input.
fn take_read(
  plan plan: Plan,
  progress progress: Progress,
  first first: Recorded,
  size size: Int,
  later later: List(Recorded),
  have have: Int,
  taking taking: Input,
) -> Result(#(Progress, Now), Mismatch) {
  use <- bool.guard(
    when: have < size,
    return: Ok(#(
      Progress(..progress, pending: PartlyRead(have:, first:, later:)),
      first.at,
    )),
  )
  let progress =
    Progress(
      ..progress,
      pending: Untouched(inputs: later),
      taken: progress.taken + 1,
    )
  case have - size, later {
    0, _ -> Ok(#(progress, first.at))
    _, [] -> Error(Unrecorded(line: plan.closing_line))
    more, [next, ..rest] ->
      case next.input {
        wire_recording.Read(bytes:) ->
          take_read(
            plan:,
            progress:,
            first: next,
            size: bit_array.byte_size(bytes),
            later: rest,
            have: more,
            taking:,
          )
        wire_recording.Accepted
        | wire_recording.Answered(..)
        | wire_recording.TimerFired(..)
        | wire_recording.PeerClosed
        | wire_recording.ReadFailed
        | wire_recording.WriteFailed
        | wire_recording.Woken
        | wire_recording.WatchEnded
        | wire_recording.Stopping ->
          Error(OutOfOrder(line: next.line, expected: next.input, taken: taking))
      }
  }
}

/// Answers the waiters whose count the shell has now reached.
fn notify_taken(progress: Progress) -> Progress {
  let #(reached, waiting) =
    list.partition(progress.waiting, fn(waiter) {
      waiter.inputs <= progress.taken
    })
  list.each(reached, fn(waiter) { process.send(waiter.reply, Ok(Nil)) })
  Progress(..progress, waiting:)
}
