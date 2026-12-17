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

import genesis_prime/platform/who_index.{type Outgoing, type WhoRow}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/otp/actor
import gleam/otp/supervision.{type ChildSpecification}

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

/// The table's actor as a permanent child, registered under `name`.
pub fn supervised(
  name _name: Name(Command(player)),
) -> ChildSpecification(Nil) {
  panic as "the who table is not built"
}

/// Starts the table's actor under `name`, as a child of the calling process.
pub fn start(name _name: Name(Command(player))) -> actor.StartResult(Nil) {
  panic as "the who table is not built"
}

/// Sends the table `change` as made by the process `from`; `Error(Nil)` when no process
/// holds the name, and the change is dropped.
pub fn apply(
  name _name: Name(Command(player)),
  from _from: Pid,
  change _change: Outgoing(player),
) -> Result(Nil, Nil) {
  panic as "the who table is not built"
}

/// Every row in the table, read from the table itself: `TableGone` when it is not there.
pub fn read_all(
  name _name: Name(Command(player)),
) -> Result(List(WhoRow(player)), TableGone) {
  panic as "the who table is not built"
}

/// The rows by a call to the table, which holds its answer until the writers it saw have ended;
/// at most `within_ms` is waited.
pub fn rows(
  name _name: Name(Command(player)),
  within_ms _within_ms: Int,
) -> Result(List(WhoRow(player)), RowsFailed) {
  panic as "the who table is not built"
}
