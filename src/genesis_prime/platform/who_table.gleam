//// The who table: the actor that owns the who list's ETS table and is the only process that
//// writes it. The index sends it each change of a row (`Apply`); any process reads the rows
//// straight from the table (`read_all`), with no call to a process that might be busy.
////
//// ```
//// who_index ──Apply(from, Put|Remove)──▶ who_table ──▶ ETS (protected, named: a row per character, a key per account)
//// a /who read ────────────────────────────────────────▶ ETS
//// the who supervisor's start ──Rows──▶ who_table ──▶ every row, once the writers it saw have ended
//// ```
////
//// Each account's key names the character whose row was put last, so that an account friend's
//// row is read by the account (`look_up_accounts`). A connection of an older login that sends
//// its row again after the newer one's leaves the account with no key once it ends, until the
//// newer one's row is sent again: at most `who_index.resend_ms` later, counted again from the end
//// of a pause of the stay (genesis_prime/character/who_list `resumed`).
////
//// The table also records when it was made (`look_up` gives it): a table just started holds no
//// row, so a reader cannot take a missing row to mean that the character left.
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
import gleam/option.{None, Some}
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

/// What a read of some characters' rows found.
pub type LookedUp(player) {
  LookedUp(
    /// The players of the asked characters that have a row, in the order asked.
    players: List(player),
    /// The asked characters whose row is kept from the asker, in the order asked: their players
    /// are not given.
    hidden: List(Int),
    /// The number of this table's start: two tables never have the same one.
    start: Int,
    /// How long ago this table was made, in milliseconds.
    age_ms: Int,
  )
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

/// Whose rows of the table a friend's read names: characters, or accounts, of which each has
/// at most one character in the world.
pub type Named {
  Characters(ids: List(Int))
  Accounts(ids: List(Int))
}

/// The players of the characters `character_ids` that have a row, each read by its key so that
/// no other row is touched, as the character `asker` is shown them, with the table's start and
/// age: `TableGone` when it is not there.
@external(erlang, "genesis_prime_who_table_ffi", "look_up")
pub fn look_up(
  name name: Name(Command(player)),
  asker asker: Int,
  character_ids character_ids: List(Int),
) -> Result(LookedUp(player), TableGone)

/// As `look_up`, of the accounts `account_ids`: the players of the characters the accounts
/// have a row for, in the order asked, and in `hidden` the accounts whose row is kept from the
/// character `asker`.
@external(erlang, "genesis_prime_who_table_ffi", "look_up_accounts")
pub fn look_up_accounts(
  name name: Name(Command(player)),
  asker asker: Int,
  account_ids account_ids: List(Int),
) -> Result(LookedUp(player), TableGone)

/// The players that meet every condition of one of the groups, chosen inside the table, so
/// that no other row is copied out of it: `TableGone` when it is not there. A row kept from the
/// character `asker` is left out, its own never.
@external(erlang, "genesis_prime_who_table_ffi", "select")
pub fn select(
  name name: Name(Command(player)),
  asker asker: Int,
  groups groups: List(List(Condition)),
) -> Result(List(player), TableGone)

/// The rows by a call to the table, which answers once no writer it watches still runs. A
/// table that is not there or ends during the call is `TableNotRunning` at once, and one that
/// does not answer in `within_ms` is `NoRowsInTime`, with nothing sent to the caller after.
pub fn rows(
  name name: Name(Command(player)),
  within_ms within_ms: Int,
) -> Result(List(WhoRow(player)), RowsFailed) {
  case process.named(name) {
    Error(Nil) -> Error(TableNotRunning)
    Ok(table) -> {
      // A helper makes the call, so that an answer that comes too late reaches a process
      // that has ended and not the caller's mailbox.
      let answer = process.new_subject()
      let caller = process.self()
      let helper =
        process.spawn_unlinked(fn() {
          call_for(table:, name:, caller:, answer:)
        })
      case process.receive(answer, within: within_ms) {
        Ok(rows) -> rows
        Error(Nil) -> {
          abandon(helper:, answer:)
          Error(NoRowsInTime)
        }
      }
    }
  }
}

/// Ends the helper and waits for it, so that it sends nothing after this, and takes what it had
/// sent by then out of the mailbox.
fn abandon(
  helper helper: Pid,
  answer answer: Subject(Result(List(WhoRow(player)), RowsFailed)),
) -> Nil {
  let ending = process.monitor(helper)
  process.kill(helper)
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(ending, fn(down) { down })
    |> process.selector_receive_forever
  let _late = process.receive(answer, within: 0)
  Nil
}

/// Makes the call of `rows` in the helper: gives `caller` the rows or that the table ended, and
/// ends with no send when the caller ends first.
fn call_for(
  table table: Pid,
  name name: Name(Command(player)),
  caller caller: Pid,
  answer answer: Subject(Result(List(WhoRow(player)), RowsFailed)),
) -> Nil {
  let reply = process.new_subject()
  let table_ends = process.monitor(table)
  let caller_ends = process.monitor(caller)
  service.send_to_holder(holder: table, name:, message: Rows(reply:))
  let outcome =
    process.new_selector()
    |> process.select_map(reply, fn(rows) { Some(Ok(rows)) })
    |> process.select_specific_monitor(table_ends, fn(_) {
      Some(Error(TableNotRunning))
    })
    |> process.select_specific_monitor(caller_ends, fn(_) { None })
    |> process.selector_receive_forever
  case outcome {
    Some(rows) -> process.send(answer, rows)
    None -> Nil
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
