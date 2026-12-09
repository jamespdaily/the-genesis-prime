//// Prepares the account of each class-and-faction row of the real-socket row bot, and
//// lists the rows' keys.
////
//// `gleam run -m bots/row_account -- --list-rows`
//// `gleam run -m bots/row_account -- --prepare [--row KEY]...`

import bots/bot_measure.{type Row}
import genesis_prime/data/table/loader/store
import pog
import tools/dev_database

/// The password of every row's account.
pub const password = "row-account"

/// What the arguments ask for.
pub type Mode {
  ListRows
  Prepare(keys: List(String))
}

/// Why the tool did not run to its end.
pub type Failure {
  WrongArguments
  UnknownKey(key: String, known: List(String))
  TablesNotRead(error: store.LoadError)
  Database(failure: dev_database.Failure)
}

/// What `prepare` found for a row's account.
pub type Outcome {
  Made
  AlreadyThere
}

/// A row and what `prepare` found for its account.
pub type Prepared {
  Prepared(row: Row, outcome: Outcome)
}

/// The mode the arguments ask for.
pub fn parse(arguments _arguments: List(String)) -> Result(Mode, Failure) {
  Error(WrongArguments)
}

/// The rows the keys name, in the order of `rows`; all of them for no key.
pub fn choose(
  rows _rows: List(Row),
  keys _keys: List(String),
) -> Result(List(Row), Failure) {
  Ok([])
}

/// The login name of the row's account.
pub fn login_name(row _row: Row) -> String {
  ""
}

/// The rows' keys, one on each line.
pub fn keys_text(rows _rows: List(Row)) -> String {
  ""
}

/// The line `--prepare` prints for a row.
pub fn prepared_line(row _row: Row, outcome _outcome: Outcome) -> String {
  ""
}

/// A sentence that says why the tool stopped.
pub fn describe(failure _failure: Failure) -> String {
  ""
}

/// The rows the tables of the folder give.
pub fn list_rows(folder _folder: String) -> Result(List(Row), Failure) {
  Ok([])
}

/// Makes the account of each row that has none, one statement for each row.
pub fn prepare(
  pool _pool: pog.Connection,
  rows _rows: List(Row),
) -> Result(List(Prepared), dev_database.Failure) {
  Ok([])
}

pub fn main() -> Nil {
  Nil
}
