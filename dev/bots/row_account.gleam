//// Prepares the account of each class-and-faction row of the row bot, and lists the rows'
//// keys, so a launcher can name the accounts before a server starts.
////
//// `gleam run -m bots/row_account -- --list-rows`
//// `gleam run -m bots/row_account -- --prepare [--row KEY]...`
////
//// ```
//// arguments ──parse──► ListRows | Prepare(keys)                         pure
//// CharacterCreation ──bot_measure.rows──► the twelve rows               read once
//// ListRows: keys_text                         one key on each line      pure
//// Prepare:  choose ──► for each row, one insert ──► Made | AlreadyThere
////           prepared_line on stdout                                     pure
//// ```
////
//// - The rows are `bot_measure.rows` over the `CharacterCreation` table in creation id
////   order; `--prepare` with no `--row` makes all of them, and a key no row has refuses the
////   whole request and prints the keys.
//// - An account is made, never a character. Each row is one statement,
////   `on conflict do nothing`, so a second run, or two at once, make each account once. It
////   names no index, since two are unique on the login name (`priv/migrations/0001`, and 0143
////   without regard to case) and two runs at once can meet at either. No transaction
////   holds the rows together: a run that stops after row k has made rows 1 to k, and the
////   next run makes the rest.
//// - A login name is `row-` and the key in lower case with its spaces as hyphens: the server
////   finds an account by `login_name = $1`, and `GENESIS_RECORD_ACCOUNTS` is read in lower
////   case, trimmed and split on commas (`sitting.accounts_to_keep`).
//// - The `prepared:` line is read by the soak launcher up to the first space after `list `
////   (`scripts/workflow/soak/run.sh`).

import argv
import bots/bot_measure.{type Row}
import bots/row_account/sql
import genesis_prime/data/table/character_creation
import genesis_prime/data/table/loader/store
import gleam/list
import gleam/result
import gleam/string
import pog
import tools/add_account
import tools/dev_database
import tools/table_folder

/// The password of every row's account. It is kept in the open: the accounts exist only in a
/// developer's database, as the sitting bot's do.
pub const password = "row-account"

/// What the arguments ask for.
pub type Mode {
  ListRows
  Prepare(keys: List(String))
}

/// Why the tool did not run to its end.
pub type Failure {
  WrongArguments
  /// No row has the key; `known` are the keys the tables give.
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

/// The mode the arguments ask for: `--list-rows` alone, or `--prepare` and any number of
/// `--row KEY` pairs, in the order given.
pub fn parse(arguments arguments: List(String)) -> Result(Mode, Failure) {
  case arguments {
    ["--list-rows"] -> Ok(ListRows)
    ["--prepare", ..rest] -> row_keys(rest, []) |> result.map(Prepare)
    _ -> Error(WrongArguments)
  }
}

fn row_keys(
  arguments: List(String),
  found: List(String),
) -> Result(List(String), Failure) {
  case arguments {
    [] -> Ok(list.reverse(found))
    ["--row", key, ..rest] -> row_keys(rest, [key, ..found])
    _ -> Error(WrongArguments)
  }
}

/// The rows the keys name, once each and in the order of `rows`; all of `rows` for no key.
/// A key no row has refuses the whole request.
pub fn choose(
  rows rows: List(Row),
  keys keys: List(String),
) -> Result(List(Row), Failure) {
  let known = list.map(rows, fn(row) { row.key })
  case keys, list.find(keys, fn(key) { !list.contains(known, key) }) {
    [], _ -> Ok(rows)
    _, Ok(key) -> Error(UnknownKey(key:, known:))
    _, Error(Nil) ->
      Ok(list.filter(rows, fn(row) { list.contains(keys, row.key) }))
  }
}

/// The login name of the row's account.
pub fn login_name(row row: Row) -> String {
  "row-" <> string.replace(string.lowercase(row.key), " ", "-")
}

/// The rows' keys, one on each line.
pub fn keys_text(rows rows: List(Row)) -> String {
  list.map(rows, fn(row) { row.key }) |> string.join("\n")
}

/// The line `--prepare` prints for a row: the launcher's list of accounts takes the login
/// name from it.
pub fn prepared_line(row row: Row, outcome outcome: Outcome) -> String {
  let found = case outcome {
    Made -> "account made"
    AlreadyThere -> "account already there"
  }
  "prepared: list "
  <> login_name(row:)
  <> " in GENESIS_RECORD_ACCOUNTS for "
  <> row.key
  <> ": "
  <> found
}

/// A sentence that says why the tool stopped.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    WrongArguments ->
      "usage: gleam run -m bots/row_account -- --list-rows | --prepare [--row \"<key>\"]..."
    UnknownKey(key:, known:) ->
      "no row has the key \""
      <> key
      <> "\"; the keys are:\n"
      <> string.join(known, "\n")
    TablesNotRead(error:) ->
      "the rows could not be listed, as the tables could not be read: "
      <> store.describe(error)
    Database(failure:) ->
      dev_database.describe(failure:, change: "prepare the row accounts")
  }
}

/// The rows the `CharacterCreation` table of the folder gives. Only that table is read.
pub fn list_rows(folder folder: String) -> Result(List(Row), Failure) {
  store.read(
    from: folder,
    entries: [character_creation.entry()],
    requirements: [],
    derivations: [],
  )
  |> result.map(fn(tables) {
    bot_measure.rows(creations: character_creation.all(tables))
  })
  |> result.map_error(TablesNotRead)
}

/// Makes the account of each row that has none, one statement for each row in order, and
/// stops at the first that fails.
pub fn prepare(
  pool pool: pog.Connection,
  rows rows: List(Row),
) -> Result(List(Prepared), dev_database.Failure) {
  list.try_map(rows, fn(row) {
    let add_account.Credentials(salt:, verifier:, game_account_id:) =
      add_account.credentials(login_name: login_name(row:), password:)
    use returned <- result.try(
      sql.insert_row_account(
        pool,
        login_name(row:),
        salt,
        verifier,
        game_account_id,
      )
      |> result.map_error(fn(error) { dev_database.failure_of(error:) }),
    )
    Ok(
      Prepared(row:, outcome: case returned.rows {
        [] -> AlreadyThere
        [_, ..] -> Made
      }),
    )
  })
}

pub fn main() -> Nil {
  dev_database.finish(result: run(), describe:)
}

fn run() -> Result(String, Failure) {
  use mode <- result.try(parse(arguments: argv.load().arguments))
  use rows <- result.try(list_rows(folder: table_folder.path()))
  case mode {
    ListRows -> Ok(keys_text(rows:))
    Prepare(keys:) -> {
      use chosen <- result.try(choose(rows:, keys:))
      use pool <- result.try(
        dev_database.connect() |> result.map_error(Database),
      )
      use prepared <- result.try(
        prepare(pool:, rows: chosen) |> result.map_error(Database),
      )
      Ok(
        list.map(prepared, fn(one) {
          prepared_line(row: one.row, outcome: one.outcome)
        })
        |> string.join("\n"),
      )
    }
  }
}
