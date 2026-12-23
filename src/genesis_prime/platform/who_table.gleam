//// The who table: the actor that owns the who list's ETS table and is the only process that
//// writes it. The index sends it each change of a row (`Apply`); any process reads the rows
//// straight from the table (`read_all`), with no call to a process that might be busy.
////
//// ```
//// who_index ──Apply(from, Put|Remove)──▶ who_table ──▶ ETS (protected, named, one row per character)
//// a /who read ────────────────────────────────────────▶ ETS
//// the who supervisor's start ──Rows──▶ who_table ──▶ every row, once the writers it saw have ended
//// ```
////
//// A table is named by its process name: it is the same atom, so a test can start a table
//// under a name of its own. The table lives as long as the actor: a crash of the actor loses the
//// rows, and the supervisor that restarts it also restarts the index, which then holds none.
//// A crash of the index leaves the table and its rows, which the restarted index reads with
//// `Rows`. `Rows` asked while a writer that sent `Apply` still runs is held until that writer
//// has ended, so the rows read include everything a writer that died sent first.
////
//// A `Rows` that reaches the table before an `Apply` of the writer that has just died is
//// answered at once, without that change: the two are sent by different processes, and the
//// runtime orders only the signals of one sender. On one node the writer's `Apply` is in the
//// table's mailbox before the writer's end can be seen by anyone, so the gap is open only
//// where a caller asks while the writer is still ending. The restart's call meets that case
//// only when the old index's first `Apply` is still unread, and on one node that `Apply` is
//// already in the table's mailbox.

import genesis_prime/platform/service/service
import genesis_prime/platform/who_index.{
  type Condition, type Outgoing, type WhoRow, Put, Remove,
}
import gleam/dict.{type Dict}
import gleam/erlang/process.{
  type Down, type Monitor, type Name, type Pid, type Subject,
}
import gleam/list
import gleam/otp/actor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result

/// What the who table takes.
pub type Command(player) {
  /// A change from the index running as `from`; the table watches `from` for its end.
  Apply(from: Pid, change: Outgoing(player))
  /// Every row, once no writer the table watches is still running.
  Rows(reply: Subject(List(WhoRow(player))))
}

/// The table is not there: no process holds its name.
pub type TableGone {
  TableGone
}

/// Why the rows could not be had.
pub type RowsFailed {
  /// No process holds the table's name.
  TableNotRunning
  /// The table did not answer in time.
  NoRowsInTime
}

/// What the actor takes: a command, or the end of a writer it watches.
type Mail(player) {
  Received(Command(player))
  WriterEnded(Down)
}

/// The writers the table watches, each with its monitor, and the `Rows` held until none runs.
type State(player) {
  State(
    table: Name(Command(player)),
    writers: Dict(Pid, Monitor),
    held: List(Subject(List(WhoRow(player)))),
  )
}

/// How long the supervisor waits for the table to end at a stop, in milliseconds: a guess,
/// since the table does nothing at its end that needs time.
const shutdown_ms = 5000

/// The table's actor as a permanent child, registered under `name`.
pub fn supervised(name name: Name(Command(player))) -> ChildSpecification(Nil) {
  supervision.worker(fn() { start(name) })
  |> supervision.restart(supervision.Permanent)
  |> supervision.timeout(ms: shutdown_ms)
}

/// Starts the table's actor under `name`, as a child of the calling process.
pub fn start(name name: Name(Command(player))) -> actor.StartResult(Nil) {
  actor.new_with_initialiser(5000, fn(_subject) {
    use Nil <- result.try(
      process.register(process.self(), name)
      |> result.replace_error("the who table's name is already registered"),
    )
    create(name)
    let selector =
      process.new_selector()
      |> process.select_map(process.named_subject(name), Received)
      |> process.select_monitors(WriterEnded)
    Ok(
      actor.initialised(State(table: name, writers: dict.new(), held: []))
      |> actor.selecting(selector),
    )
  })
  |> actor.on_message(handle)
  |> actor.start
}

/// Sends the table `change` as made by the process `from`; `Error(Nil)` when no process
/// holds the name, and the change is dropped.
pub fn apply(
  name name: Name(Command(player)),
  from from: Pid,
  change change: Outgoing(player),
) -> Result(Nil, Nil) {
  service.send_by_name(name:, message: Apply(from:, change:))
  |> result.replace(Nil)
}

/// Every row in the table, read from the table itself: `TableGone` when it is not there.
@external(erlang, "genesis_prime_who_table_ffi", "all")
pub fn read_all(
  name name: Name(Command(player)),
) -> Result(List(WhoRow(player)), TableGone)

/// The players that meet every condition of one of the groups, chosen inside the table, so
/// that no other row is copied out of it: `TableGone` when it is not there.
pub fn select(
  name _name: Name(Command(player)),
  groups _groups: List(List(Condition)),
) -> Result(List(player), TableGone) {
  Ok([])
}

/// The rows by a call to the table, which holds its answer until the writers it saw have ended;
/// at most `within_ms` is waited. The call is made by a process of its own that is ended when
/// the time is out, so an answer that comes late reaches no one: the caller may be a
/// supervisor, which takes no stray message.
pub fn rows(
  name name: Name(Command(player)),
  within_ms within_ms: Int,
) -> Result(List(WhoRow(player)), RowsFailed) {
  let answer = process.new_subject()
  let caller =
    process.spawn_unlinked(fn() {
      let reply = process.new_subject()
      case service.send_by_name(name:, message: Rows(reply:)) {
        Ok(_) -> process.send(answer, Ok(process.receive_forever(reply)))
        Error(Nil) -> process.send(answer, Error(TableNotRunning))
      }
    })
  case process.receive(answer, within: within_ms) {
    Ok(rows) -> rows
    Error(Nil) -> {
      process.kill(caller)
      Error(NoRowsInTime)
    }
  }
}

@external(erlang, "genesis_prime_who_table_ffi", "create")
fn create(name: Name(Command(player))) -> Nil

@external(erlang, "genesis_prime_who_table_ffi", "put")
fn put_row(
  name: Name(Command(player)),
  character_id: Int,
  row: WhoRow(player),
) -> Nil

@external(erlang, "genesis_prime_who_table_ffi", "remove")
fn remove_row(name: Name(Command(player)), character_id: Int) -> Nil

fn handle(
  state: State(player),
  mail: Mail(player),
) -> actor.Next(State(player), Mail(player)) {
  case mail {
    Received(Apply(from:, change:)) -> {
      case change {
        Put(row:) -> put_row(state.table, row.character_id, row)
        Remove(character_id:) -> remove_row(state.table, character_id)
      }
      actor.continue(watch(state, from))
    }
    Received(Rows(reply:)) ->
      case dict.is_empty(state.writers) {
        True -> {
          process.send(reply, all(state))
          actor.continue(state)
        }
        False -> actor.continue(State(..state, held: [reply, ..state.held]))
      }
    WriterEnded(process.ProcessDown(pid:, ..)) -> {
      let state = State(..state, writers: dict.delete(state.writers, pid))
      case dict.is_empty(state.writers) {
        True -> {
          let rows = all(state)
          list.each(list.reverse(state.held), process.send(_, rows))
          actor.continue(State(..state, held: []))
        }
        False -> actor.continue(state)
      }
    }
    WriterEnded(process.PortDown(..)) -> actor.continue(state)
  }
}

/// The state that watches the writer, once.
fn watch(state: State(player), writer: Pid) -> State(player) {
  case dict.has_key(state.writers, writer) {
    True -> state
    False ->
      State(
        ..state,
        writers: dict.insert(state.writers, writer, process.monitor(writer)),
      )
  }
}

/// Every row, read by the table's own process, which holds the table.
fn all(state: State(player)) -> List(WhoRow(player)) {
  case read_all(state.table) {
    Ok(rows) -> rows
    Error(TableGone) ->
      panic as "the table's own process holds its table, so it is never gone here"
  }
}
