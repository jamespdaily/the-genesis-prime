//// The who table's actor, run on its own. Expected values come from the contract in the doc
//// comment of `genesis_prime/platform/who_table`: the index's changes reach the table's rows,
//// any process reads the rows straight from the table, a read of a table that is not there is
//// an error and a send to it is dropped, and `Rows` is held until every writer the table saw
//// has ended. The rows are of `String` players: the table never reads a player. A test's
//// table is named by a name of its own, which is the table's ETS name too.

import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/who_index.{type WhoRow, Put, Remove, WhoRow}
import genesis_prime/platform/who_table.{type Command, NoRowsInTime, TableGone}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/int
import gleam/list
import root/ask_support
import support/event_wait
import tools/open_wait
import tools/owned_test

fn row(character character: Int, name name: String) -> WhoRow(String) {
  WhoRow(
    character_id: character,
    connection: ConnectionId(character),
    player: name,
  )
}

fn sorted(rows: List(WhoRow(String))) -> List(WhoRow(String)) {
  list.sort(rows, by: fn(a, b) { int.compare(a.character_id, b.character_id) })
}

/// The rows the table holds, in character order, or the reason there are none.
fn read(
  table table: Name(Command(String)),
) -> Result(List(WhoRow(String)), who_table.TableGone) {
  case who_table.read_all(table) {
    Ok(rows) -> Ok(sorted(rows))
    Error(gone) -> Error(gone)
  }
}

/// A table under a supervisor of its own that ends with the test, under a name made now. The
/// supervisor's pid is given too, for a test that ends the table.
fn started() -> #(Name(Command(String)), Pid) {
  let table = process.new_name("who_table_test")
  let tree = ask_support.start_tree(who_table.supervised(table))
  #(table, tree)
}

/// A process that sends the table the changes as its own writer, then waits to be released
/// and ends. The subject releases it.
fn writer(
  table table: Name(Command(String)),
  changes changes: List(who_index.Outgoing(String)),
) -> #(Pid, Subject(Nil)) {
  let ready = process.new_subject()
  let pid =
    process.spawn_unlinked(fn() {
      let release = process.new_subject()
      list.each(changes, fn(change) {
        let assert Ok(Nil) =
          who_table.apply(name: table, from: process.self(), change:)
          as "the table is running"
        Nil
      })
      process.send(ready, release)
      open_wait.received(from: release, what: "the test to release the writer")
    })
  let release =
    open_wait.received(from: ready, what: "the writer to send its changes")
  #(pid, release)
}

pub fn a_put_is_read_by_another_process_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(table, _) = started()
  let anna = row(character: 7, name: "Anna")
  let assert Ok(Nil) =
    who_table.apply(name: table, from: process.self(), change: Put(anna))
    as "the table is running"
  event_wait.until("the table to hold the put row", fn() {
    read(table:) == Ok([anna])
  })
  let seen = process.new_subject()
  let _reader =
    process.spawn_unlinked(fn() { process.send(seen, read(table:)) })
  assert open_wait.received(from: seen, what: "the other process's read")
    == Ok([anna])
    as "a process that is not the writer reads the row from the table"
}

pub fn a_remove_deletes_the_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(table, _) = started()
  let anna = row(character: 7, name: "Anna")
  let ben = row(character: 8, name: "Ben")
  let apply = fn(change) {
    let assert Ok(Nil) =
      who_table.apply(name: table, from: process.self(), change:)
      as "the table is running"
    Nil
  }
  apply(Put(anna))
  apply(Put(ben))
  event_wait.until("the table to hold both rows", fn() {
    read(table:) == Ok([anna, ben])
  })
  apply(Remove(character_id: 7))
  event_wait.until("the table to hold only Ben's row", fn() {
    read(table:) == Ok([ben])
  })
  // A remove of a character that holds no row changes nothing.
  apply(Remove(character_id: 7))
  apply(Put(row(character: 9, name: "Cy")))
  event_wait.until(
    "the table to hold Ben's row and Cy's, after the second remove",
    fn() { read(table:) == Ok([ben, row(character: 9, name: "Cy")]) },
  )
  apply(Remove(character_id: 9))
  event_wait.until("the table to hold only Ben's row again", fn() {
    read(table:) == Ok([ben])
  })
  // A put of a held character replaces its row, as the index's `Enter` of a changed row does.
  let leveled = row(character: 8, name: "Ben 2")
  apply(Put(leveled))
  event_wait.until("the table to hold Ben's new row", fn() {
    read(table:) == Ok([leveled])
  })
}

pub fn a_read_of_a_missing_table_is_an_error_not_a_crash_test() -> Nil {
  use <- owned_test.run(10_000)
  let never_started = process.new_name("who_table_never_started")
  assert who_table.read_all(never_started) == Error(TableGone)
    as "no process ever held the name"
  let #(table, tree) = started()
  assert read(table:) == Ok([]) as "a started table holds no rows"
  process.kill(tree)
  event_wait.until("the table's process to end with its supervisor", fn() {
    process.named(table) == Error(Nil)
  })
  assert who_table.read_all(table) == Error(TableGone)
    as "the table's process ended, and the rows with it"
}

pub fn a_send_to_a_missing_table_is_dropped_not_a_crash_test() -> Nil {
  use <- owned_test.run(10_000)
  let never_started = process.new_name("who_table_never_started")
  assert who_table.apply(
      name: never_started,
      from: process.self(),
      change: Put(row(character: 7, name: "Anna")),
    )
    == Error(Nil)
    as "a name no process holds drops the change and says so"
  let #(table, tree) = started()
  process.kill(tree)
  event_wait.until("the table's process to end with its supervisor", fn() {
    process.named(table) == Error(Nil)
  })
  assert who_table.apply(
      name: table,
      from: process.self(),
      change: Remove(character_id: 7),
    )
    == Error(Nil)
    as "a table that has ended drops the change too"
}

pub fn rows_waits_for_the_writers_end_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(table, _) = started()
  let anna = row(character: 7, name: "Anna")
  let #(writer, release) = writer(table:, changes: [Put(anna)])
  event_wait.until("the table to hold the writer's row", fn() {
    read(table:) == Ok([anna])
  })
  // The writer runs, so the rows are not given: another change of it may still come. The wait
  // is the call's own limit, 100 ms, the one time in this file.
  assert who_table.rows(table, within_ms: 100) == Error(NoRowsInTime)
    as "the writer still runs"
  // A call made while the writer runs is answered when it ends.
  let answered = process.new_subject()
  let _caller =
    process.spawn_unlinked(fn() {
      process.send(
        answered,
        who_table.rows(table, within_ms: ask_support.beyond_the_test_ms),
      )
    })
  let ended = process.monitor(writer)
  process.send(release, Nil)
  let _reason = ask_support.ended(watched: ended, what: "the writer to end")
  assert open_wait.received(
      from: answered,
      what: "the rows after the writer's end",
    )
    == Ok([anna])
    as "the rows are given once the writer has ended, with what it sent"
}

pub fn rows_with_no_writer_answers_at_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(table, _) = started()
  assert who_table.rows(table, within_ms: ask_support.beyond_the_test_ms)
    == Ok([])
    as "no writer ever sent a change, so nothing is waited for"
  // A writer that has ended before the call is not waited for either.
  let anna = row(character: 7, name: "Anna")
  let #(writer, release) = writer(table:, changes: [Put(anna)])
  event_wait.until("the table to hold the writer's row", fn() {
    read(table:) == Ok([anna])
  })
  let ended = process.monitor(writer)
  process.send(release, Nil)
  let _reason = ask_support.ended(watched: ended, what: "the writer to end")
  let assert Ok(rows) =
    who_table.rows(table, within_ms: ask_support.beyond_the_test_ms)
    as "the writer has ended"
  assert sorted(rows) == [anna] as "the row of a writer that has ended is given"
}
