//// The row account tool (`bots/row_account`): which rows it lists and prepares, the account
//// each row gets, and that a second or a parallel run changes nothing. Expected values come
//// from these places.
//// - The twelve rows' keys and their order: the first column of
////   `test/fixture/bot_measure/baseline.tsv`, the committed record of the twelve rows
////   (`bot_measure` joins on them). Their creation ids are the ID column of the fixture's
////   `CharacterCreation` rows that are enabled, start 4, race 1, sex 1: 466, 473, 474, 475,
////   476, 477, 478, 481, 482, 483, 488, 489, which are Warrior Exile, ESPer Exile,
////   Spellslinger Exile, Engineer Exile, Stalker Exile, Medic Exile, Warrior Dominion,
////   Spellslinger Dominion, Engineer Dominion, Stalker Dominion, ESPer Dominion and Medic
////   Dominion (classId and factionId of those rows).
//// - A login name is found as the server finds an account, `login_name = $1` exactly
////   (`find_account.sql`); it is named in `GENESIS_RECORD_ACCOUNTS` as
////   `sitting.accounts_to_keep` reads that list (lower case, trimmed, split on commas); and
////   the soak launcher reads it from the `prepared:` line up to the first space
////   (`scripts/workflow/soak/run.sh`).
//// - A stored verifier is the one `srp.verifier` gives for the login name, the password and
////   the stored salt: what the login compares against.
//// - The table `account` and its unique index on `login_name` (`priv/migrations/0001`).

import bots/bot_measure.{type Row}
import bots/row_account.{
  type Prepared, AlreadyThere, Made, Prepare, Prepared, TablesNotRead,
  UnknownKey,
}
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/data/table/loader/store
import genesis_prime/platform/login/srp
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/list
import gleam/string
import pog
import simplifile
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table
import tools/open_wait
import tools/owned_test

/// The creation ids of the twelve rows, in order (see the module's list).
const creation_ids = [466, 473, 474, 475, 476, 477, 478, 481, 482, 483, 488, 489]

/// The twelve rows the fixture's `CharacterCreation` rows give.
fn fixture_rows() -> List(Row) {
  bot_measure.rows(creations: creation_table.all(fixture_tables.shared()))
}

/// The twelve keys as the committed baseline holds them: its first column.
fn baseline_keys() -> List(String) {
  let assert Ok(text) = simplifile.read("test/fixture/bot_measure/baseline.tsv")
    as "the committed baseline is readable"
  string.split(text, "\n")
  |> list.filter(fn(line) { line != "" })
  |> list.map(fn(line) {
    let assert [key, ..] = string.split(line, "\t")
      as "a line has a first column"
    key
  })
}

fn row_named(key key: String) -> Row {
  let assert Ok(row) = list.find(fixture_rows(), fn(row) { row.key == key })
    as "the fixture holds a row of this key"
  row
}

fn outcomes(prepared prepared: List(Prepared)) -> List(row_account.Outcome) {
  list.map(prepared, fn(one) { one.outcome })
}

pub fn the_rows_listed_are_the_twelve_keys_in_creation_id_order_one_on_each_line_test() -> Nil {
  use <- owned_test.run(10_000)
  let expected = baseline_keys()
  assert list.length(expected) == 12
    as "the baseline holds the twelve rows, so the comparison is not empty"
  assert string.split(row_account.keys_text(rows: fixture_rows()), "\n")
    == expected
    as "the twelve keys, one on each line, in the order of the rows' creation ids"
}

pub fn a_key_no_row_has_is_refused_with_the_keys_the_tables_give_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = fixture_rows()
  let known = baseline_keys()
  // Each case: the keys asked for, and the first of them that no row has.
  let cases = [
    #(["Mage Dominion"], "Mage Dominion"),
    #(["warrior exile"], "warrior exile"),
    #(["Warrior  Exile"], "Warrior  Exile"),
    #(["Warrior"], "Warrior"),
    #([""], ""),
    #(["Warrior Exile", "Mage Dominion"], "Mage Dominion"),
  ]
  list.each(cases, fn(one) {
    let #(keys, unknown) = one
    let wanted = UnknownKey(key: unknown, known:)
    assert row_account.choose(rows:, keys:) == Error(wanted)
      as { "the keys " <> string.inspect(keys) <> " are refused as a whole" }
    let text = row_account.describe(failure: wanted)
    assert string.contains(text, unknown)
      as { "the refusal names the key " <> string.inspect(unknown) }
    assert list.filter(string.split(text, "\n"), list.contains(known, _))
      == known
      as "each known key is a line of the refusal, in order"
  })
}

pub fn no_key_chooses_all_twelve_rows_and_named_keys_choose_their_rows_in_creation_id_order_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = fixture_rows()
  // Each case: the keys asked for, and the creation ids of the rows chosen.
  let cases = [
    #([], creation_ids),
    #(["Medic Dominion"], [489]),
    #(["Medic Dominion", "Warrior Exile"], [466, 489]),
    #(["Warrior Exile", "Warrior Exile"], [466]),
  ]
  list.each(cases, fn(one) {
    let #(keys, ids) = one
    let assert Ok(chosen) = row_account.choose(rows:, keys:)
      as { "the keys " <> string.inspect(keys) <> " all name a row" }
    assert list.map(chosen, fn(row) { row.creation_id }) == ids
      as { "the rows chosen by " <> string.inspect(keys) }
  })
}

pub fn arguments_that_name_no_mode_or_two_modes_or_a_stray_word_are_refused_with_the_usage_test() -> Nil {
  use <- owned_test.run(10_000)
  let accepted = [
    #(["--list-rows"], row_account.ListRows),
    #(["--prepare"], Prepare(keys: [])),
    #(["--prepare", "--row", "Warrior Exile"], Prepare(keys: ["Warrior Exile"])),
    #(
      ["--prepare", "--row", "Warrior Exile", "--row", "Medic Dominion"],
      Prepare(keys: ["Warrior Exile", "Medic Dominion"]),
    ),
  ]
  list.each(accepted, fn(one) {
    assert row_account.parse(arguments: one.0) == Ok(one.1)
      as { "accepted: " <> string.inspect(one.0) }
  })
  let refused = [
    [],
    ["--row", "X"],
    ["--list-rows", "--prepare"],
    ["--list-rows", "--row", "X"],
    ["--prepare", "--row"],
    ["--prepare", "--rows", "X"],
    ["--prepare", "Warrior Exile"],
  ]
  list.each(refused, fn(arguments) {
    assert row_account.parse(arguments:) == Error(row_account.WrongArguments)
      as { "refused: " <> string.inspect(arguments) }
  })
  assert string.starts_with(
    row_account.describe(failure: row_account.WrongArguments),
    "usage: gleam run -m bots/row_account -- ",
  )
    as "the refusal is the usage line, which names the tool and its flags"
}

pub fn a_login_name_is_lower_case_with_no_space_or_comma_and_is_its_rows_own_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = fixture_rows()
  let names = list.map(rows, row_account.login_name)
  list.each(names, fn(name) {
    assert name == string.lowercase(name)
      as { name <> ": a name with a capital cannot be named in the list" }
    assert !string.contains(name, " ") && !string.contains(name, ",")
      as { name <> ": a space ends the launcher's reading, a comma the list's" }
    assert !string.starts_with(name, "sitting-bot")
      as { name <> ": the sitting bot's accounts are its own" }
  })
  assert list.length(list.unique(names)) == list.length(rows)
    as "each row has a login name of its own"
  assert row_account.login_name(row: row_named(key: "Warrior Exile"))
    == "row-warrior-exile"
  assert row_account.login_name(row: row_named(key: "ESPer Dominion"))
    == "row-esper-dominion"
}

pub fn a_table_folder_that_cannot_be_read_is_refused_and_lists_no_key_test() -> Nil {
  use <- owned_test.run(10_000)
  use folder <- planted_table.in_folder([])
  let result = row_account.list_rows(folder:)
  let assert Error(failure) = result
    as "a folder with no CharacterCreation.tbl gives no rows"
  assert failure
    == TablesNotRead(store.TableFileUnreadable(
      "CharacterCreation",
      simplifile.Enoent,
    ))
    as "the loader's own refusal, naming the table"
  assert string.contains(row_account.describe(failure:), "CharacterCreation")
    as "the sentence names the table that could not be read"
}

/// A pool of two connections on a migrated database of the test's own, with its
/// name.
fn pool() -> #(String, pog.Connection) {
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  #(
    database,
    content_support.connect_with(config: database_support.config(
      for: shared.settings,
      database:,
      pool_name: process.new_name("row_account_pool"),
      pool_size: 2,
    )),
  )
}

fn count(database database: String, table table: String) -> Int {
  content_support.count(database:, sql: "select count(*) from " <> table)
}

pub fn preparing_the_twelve_rows_makes_twelve_accounts_and_no_character_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(database, pool) = pool()
  let rows = fixture_rows()
  let assert Ok(prepared) = row_account.prepare(pool:, rows:)
    as "the twelve accounts were prepared"
  assert prepared == list.map(rows, fn(row) { Prepared(row:, outcome: Made) })
    as "each row, in order, was made"
  assert count(database:, table: "account") == 12
  assert count(database:, table: "character") == 0
    as "an account is made for a row, and no character"
  assert stored_logins(pool:)
    == list.sort(list.map(rows, row_account.login_name), string.compare)
    as "the accounts are those of the rows' login names"
}

/// The login names of every account, in order.
fn stored_logins(pool pool: pog.Connection) -> List(String) {
  let assert Ok(returned) =
    pog.query("select login_name from account order by login_name")
    |> pog.returning(decode.at([0], decode.string))
    |> pog.execute(pool)
    as "the login names read"
  returned.rows
}

pub fn a_prepared_accounts_verifier_is_the_one_the_row_password_gives_with_its_salt_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_database, pool) = pool()
  let row = row_named(key: "Medic Exile")
  let assert Ok(_) = row_account.prepare(pool:, rows: [row])
    as "the row's account was prepared"
  let login_name = row_account.login_name(row:)
  let assert Ok(returned) =
    pog.query(
      "select srp_salt, srp_verifier from account where login_name = $1",
    )
    |> pog.parameter(pog.text(login_name))
    |> pog.returning({
      use salt <- decode.field(0, decode.bit_array)
      use verifier <- decode.field(1, decode.bit_array)
      decode.success(#(salt, verifier))
    })
    |> pog.execute(pool)
    as "the stored credentials read"
  let assert [#(salt, verifier)] = returned.rows as "the row has one account"
  assert verifier
    == srp.verifier(name: login_name, password: row_account.password, salt:)
    as "the login compares the client's proof with this verifier"
}

/// An account as the table holds it, whole.
type Stored {
  Stored(
    account_id: Int,
    login_name: String,
    salt: BitArray,
    verifier: BitArray,
    game_account_id: String,
    created_at: String,
  )
}

/// The accounts of these rows, whole, in login name order.
fn stored(pool pool: pog.Connection, rows rows: List(Row)) -> List(Stored) {
  let assert Ok(returned) =
    pog.query(
      "select account_id, login_name, srp_salt, srp_verifier, game_account_id::text, created_at::text from account where login_name = any($1) order by login_name",
    )
    |> pog.parameter(pog.array(pog.text, list.map(rows, row_account.login_name)))
    |> pog.returning({
      use account_id <- decode.field(0, decode.int)
      use login_name <- decode.field(1, decode.string)
      use salt <- decode.field(2, decode.bit_array)
      use verifier <- decode.field(3, decode.bit_array)
      use game_account_id <- decode.field(4, decode.string)
      use created_at <- decode.field(5, decode.string)
      decode.success(Stored(
        account_id:,
        login_name:,
        salt:,
        verifier:,
        game_account_id:,
        created_at:,
      ))
    })
    |> pog.execute(pool)
    as "the accounts read"
  returned.rows
}

pub fn an_account_already_there_is_left_as_it_is_and_the_rest_are_made_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(database, pool) = pool()
  let rows = fixture_rows()
  let first_five = list.take(rows, 5)
  let assert Ok(first) = row_account.prepare(pool:, rows: first_five)
    as "five rows were prepared"
  assert outcomes(prepared: first) == list.repeat(Made, 5)
  let five_before = stored(pool:, rows: first_five)
  assert list.length(five_before) == 5
    as "the five accounts were read before the rest are made"
  let assert Ok(second) = row_account.prepare(pool:, rows:)
    as "all twelve were prepared beside five that were there"
  assert outcomes(prepared: second)
    == list.append(list.repeat(AlreadyThere, 5), list.repeat(Made, 7))
    as "the five are found, and the other seven are made"
  assert stored(pool:, rows: first_five) == five_before
    as "an account that was there is the same account, byte for byte"
  assert count(database:, table: "account") == 12
  let all_before = stored(pool:, rows:)
  let assert Ok(third) = row_account.prepare(pool:, rows:)
    as "a second run of all twelve ends well"
  assert outcomes(prepared: third) == list.repeat(AlreadyThere, 12)
  assert stored(pool:, rows:) == all_before as "a second run changes no account"
  assert count(database:, table: "account") == 12
}

pub fn two_prepares_at_once_leave_one_account_for_each_row_and_make_each_row_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(database, pool) = pool()
  let rows = fixture_rows()
  let done = process.new_subject()
  list.each([1, 2], fn(_) {
    process.spawn(fn() { process.send(done, row_account.prepare(pool:, rows:)) })
  })
  let first = open_wait.received(from: done, what: "the first prepare's answer")
  let second =
    open_wait.received(from: done, what: "the second prepare's answer")
  let assert Ok(first) = first as "a prepare that runs beside another ends well"
  let assert Ok(second) = second as "so does the other"
  let all = outcomes(prepared: list.append(first, second))
  assert list.length(list.filter(all, fn(outcome) { outcome == Made })) == 12
    as "each row's account was made once, by one of the two runs"
  assert list.length(list.filter(all, fn(outcome) { outcome == AlreadyThere }))
    == 12
    as "the other run found it there"
  assert count(database:, table: "account") == 12
  assert count(database:, table: "character") == 0
}

pub fn a_prepared_line_names_the_login_name_where_the_launcher_reads_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let lead = "prepared: list "
  list.each(fixture_rows(), fn(row) {
    list.each([Made, AlreadyThere], fn(outcome) {
      let line = row_account.prepared_line(row:, outcome:)
      let context = row.key <> ": " <> line
      assert string.starts_with(line, lead) as context
      assert !string.contains(line, "\n") as context
      assert string.contains(line, row.key) as context
      let after = string.drop_start(line, string.length(lead))
      let assert Ok(#(login_name, tail)) = string.split_once(after, " ")
        as { "a space follows the login name: " <> context }
      assert login_name == row_account.login_name(row:) as context
      assert string.starts_with(tail, "in GENESIS_RECORD_ACCOUNTS") as context
      case outcome {
        Made -> {
          assert string.contains(line, "made") as context
          assert !string.contains(line, "already there") as context
        }
        AlreadyThere -> {
          assert string.contains(line, "already there") as context
        }
      }
    })
  })
}
