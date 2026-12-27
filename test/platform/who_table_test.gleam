//// The who table's actor, run on its own. Expected values come from the contract in the doc
//// comment of `genesis_prime/platform/who_table`: the index's changes reach the table's rows,
//// any process reads the rows straight from the table, a read of a table that is not there is
//// an error and a send to it is dropped, and `Rows` is held until every writer the table saw
//// has ended. The rows are of `String` players, since the table never reads a player, but for
//// the select, which keeps the who list's players by their numeric fields. A test's table is
//// named by a name of its own, which is the table's ETS name too.

import genesis_prime/data/message/who_request.{WhoRequest}
import genesis_prime/data/message/who_term
import genesis_prime/data/message/who_term_class
import genesis_prime/data/message/who_term_faction
import genesis_prime/data/message/who_term_level
import genesis_prime/data/message/who_term_path
import genesis_prime/data/message/who_term_race
import genesis_prime/data/message/who_term_zone
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/who_index.{type WhoRow, Put, Remove, WhoRow}
import genesis_prime/platform/who_table.{
  type Command, type RowsFailed, NoRowsInTime, TableGone, TableNotRunning,
}
import genesis_prime/root/server
import genesis_prime/shared/chat/who.{type WhoPlayer, WhoPlayer}
import gleam/dict
import gleam/dynamic.{type Dynamic}
import gleam/erlang/atom.{type Atom}
import gleam/erlang/process.{type Name, type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/otp/static_supervisor as supervisor
import gleam/string
import root/ask_support
import support/driven_time
import support/event_wait
import support/game_connection_support
import support/login_support
import support/mailbox_support
import support/supervisor_children
import support/who_support
import tools/dashboard/dashboard_coverage_support
import tools/open_wait
import tools/owned_test

fn row(character character: Int, name name: String) -> WhoRow(String) {
  WhoRow(
    character_id: character,
    connection: ConnectionId(character),
    player: name,
    hides: who_index.hides_nobody(),
    account_id: 1000 + character,
  )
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
  table table: Name(Command(player)),
  changes changes: List(who_index.Outgoing(player)),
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
    who_support.rows(table) == Ok([anna])
  })
  let seen = process.new_subject()
  let _reader =
    process.spawn_unlinked(fn() { process.send(seen, who_support.rows(table)) })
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
    who_support.rows(table) == Ok([anna, ben])
  })
  apply(Remove(character_id: 7))
  event_wait.until("the table to hold only Ben's row", fn() {
    who_support.rows(table) == Ok([ben])
  })
  // The removed row's account key is gone with it, and Ben's stays.
  let assert Ok(by_account) = who_table.look_up_accounts(table, 0, [1007, 1008])
  assert by_account.players == ["Ben"]
  // A remove of a character that holds no row changes nothing.
  apply(Remove(character_id: 7))
  apply(Put(row(character: 9, name: "Cy")))
  event_wait.until(
    "the table to hold Ben's row and Cy's, after the second remove",
    fn() { who_support.rows(table) == Ok([ben, row(character: 9, name: "Cy")]) },
  )
  apply(Remove(character_id: 9))
  event_wait.until("the table to hold only Ben's row again", fn() {
    who_support.rows(table) == Ok([ben])
  })
  // A put of a held character replaces its row, as the index's `Enter` of a changed row does.
  let leveled = row(character: 8, name: "Ben 2")
  apply(Put(leveled))
  event_wait.until("the table to hold Ben's new row", fn() {
    who_support.rows(table) == Ok([leveled])
  })
}

pub fn a_read_of_a_missing_table_is_an_error_not_a_crash_test() -> Nil {
  use <- owned_test.run(10_000)
  let never_started = process.new_name("who_table_never_started")
  assert who_table.read_all(never_started) == Error(TableGone)
    as "no process ever held the name"
  let #(table, tree) = started()
  assert who_support.rows(table) == Ok([]) as "a started table holds no rows"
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
    who_support.rows(table) == Ok([anna])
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
    who_support.rows(table) == Ok([anna])
  })
  let ended = process.monitor(writer)
  process.send(release, Nil)
  let _reason = ask_support.ended(watched: ended, what: "the writer to end")
  let assert Ok(rows) =
    who_table.rows(table, within_ms: ask_support.beyond_the_test_ms)
    as "the writer has ended"
  assert who_support.sorted(rows) == [anna]
    as "the row of a writer that has ended is given"
}

/// A player the table's select reads, at `level` in zone 6009 and of class 2.
fn player(character: Int, level level: Int) -> WhoPlayer {
  WhoPlayer(
    ..who_support.player(character:, name: "P" <> int.to_string(character)),
    level:,
    class_id: 2,
    world_zone_id: 6009,
  )
}

pub fn a_numeric_who_term_filters_inside_the_table_test() -> Nil {
  use <- owned_test.run(30_000)
  let table = process.new_name("who_table_test")
  let _tree = ask_support.start_tree(who_table.supervised(table))
  let tables = game_connection_support.settings().tables
  let wanted = player(1, level: 10)
  // Each other player differs from the wanted one in one field.
  let players = [
    wanted,
    player(2, level: 20),
    WhoPlayer(..player(3, level: 10), race_id: 4),
    WhoPlayer(..player(4, level: 10), class_id: 3),
    WhoPlayer(..player(5, level: 10), path: 1),
    WhoPlayer(..player(6, level: 10), faction_id: 167),
    WhoPlayer(..player(7, level: 10), world_zone_id: 1304),
  ]
  list.each(players, fn(player) {
    let row =
      WhoRow(
        character_id: player.character_id,
        connection: ConnectionId(player.character_id),
        player:,
        hides: who_index.hides_nobody(),
        account_id: player.account_id,
      )
    let assert Ok(Nil) =
      who_table.apply(name: table, from: process.self(), change: Put(row))
      as "the table is running"
    Nil
  })
  event_wait.until("the table to hold every row", fn() {
    case who_table.read_all(table) {
      Ok(rows) -> list.length(rows) == list.length(players)
      Error(TableGone) -> False
    }
  })
  let zone = who_term.Zone(who_term_zone.WhoTermZone(world_zone_id: 4961))
  // Each term, and the one player it leaves out.
  list.each(
    [
      #(who_term.Level(who_term_level.WhoTermLevel(lowest: 10, top: 20)), 2),
      #(who_term.Race(who_term_race.WhoTermRace(race_id: 1)), 3),
      #(who_term.Class(who_term_class.WhoTermClass(class_id: 2)), 4),
      #(who_term.Path(who_term_path.WhoTermPath(path: 0)), 5),
      #(who_term.Faction(who_term_faction.WhoTermFaction(faction_id: 166)), 6),
      #(zone, 7),
    ],
    fn(row) {
      let #(term, left_out) = row
      let request = WhoRequest(terms: [term], group_values: [])
      let conditions = who.conditions(tables:, asker: wanted, request:)
      let assert Ok(selected) = who_table.select(table, 0, conditions)
        as "the table is running"
      assert list.sort(
          list.map(selected, fn(player) { player.character_id }),
          int.compare,
        )
        == list.filter_map(players, fn(player) {
          case player.character_id == left_out {
            True -> Error(Nil)
            False -> Ok(player.character_id)
          }
        })
        as "the select copies out no player the term excludes"
    },
  )
}

/// A caller of `rows` while the table is suspended, so that the table answers nothing: the
/// table, the caller and what the caller is given.
fn suspended_call(
  table table: Name(Command(String)),
  within_ms within_ms: Int,
) -> #(Pid, Pid, Subject(Result(List(WhoRow(String)), RowsFailed))) {
  let holder = dashboard_coverage_support.holder(table)
  assert ask_support.suspend_process(holder)
  let answered = process.new_subject()
  let caller =
    process.spawn_unlinked(fn() {
      process.send(answered, who_table.rows(table, within_ms:))
      process.sleep_forever()
    })
  #(holder, caller, answered)
}

/// A `suspended_call` that has waited until its call is in the table's mailbox, with the
/// helper that makes the call for the caller. The call's own limit must not run out here.
fn waiting_call(
  table table: Name(Command(String)),
  within_ms within_ms: Int,
) -> #(Pid, Pid, Pid, Subject(Result(List(WhoRow(String)), RowsFailed))) {
  let #(holder, caller, answered) = suspended_call(table:, within_ms:)
  event_wait.until("the call to wait in the table's mailbox", fn() {
    mailbox_support.rows_callers(holder) != []
  })
  let assert [helper] = mailbox_support.rows_callers(holder) as "one call waits"
  #(holder, caller, helper, answered)
}

pub fn a_table_that_dies_during_a_rows_call_ends_it_at_once_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(table, _) = started()
  let #(holder, caller, _, answered) =
    waiting_call(table:, within_ms: ask_support.beyond_the_test_ms)
  process.kill(holder)
  assert open_wait.received(from: answered, what: "the call to end")
    == Error(TableNotRunning)
    as "the table's end ends the call, not the call's own limit"
  process.kill(caller)
  // In the who tree, the index's start makes such a call: it ends with the table, so the
  // supervisor counts the table's end and no time-out after it.
  let settings = login_support.servers_settings_on(time: driven_time.new())
  let settings =
    server.Settings(
      ..settings,
      who: server.Who(
        ..settings.who,
        rows_call_ms: ask_support.beyond_the_test_ms,
      ),
    )
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(server.who(settings))
    |> supervisor.start
    as "the tree started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  let assert [who_supervisor] = supervisor_children.in_start_order(tree.pid)
    as "the who supervisor runs"
  // A writer that lives holds every rows call of this table.
  let #(_, _) = writer(table: settings.who.table, changes: [Remove(0)])
  let old_table = dashboard_coverage_support.holder(settings.who.table)
  let old_index = dashboard_coverage_support.holder(settings.who.index)
  process.kill(old_index)
  event_wait.until("the new index to wait for its rows", fn() {
    mailbox_support.monitored_by(old_table) != []
    && mailbox_support.queued(old_table) == 0
    && process.named(settings.who.index) == Error(Nil)
  })
  process.kill(old_table)
  let _table =
    ask_support.await_new_pid(name: settings.who.table, not: old_table)
  let _index =
    ask_support.await_new_pid(name: settings.who.index, not: old_index)
  // Five restarts in a minute are allowed: the index's end and the table's end are two.
  list.each([1, 2, 3], fn(_) {
    let old = dashboard_coverage_support.holder(settings.who.index)
    process.kill(old)
    let _new = ask_support.await_new_pid(name: settings.who.index, not: old)
    Nil
  })
  assert process.is_alive(who_supervisor)
    as "five restarts are within the limit"
  let ended = process.monitor(who_supervisor)
  process.kill(dashboard_coverage_support.holder(settings.who.index))
  let _reason =
    ask_support.ended(
      watched: ended,
      what: "the who supervisor to end at the sixth restart",
    )
  Nil
}

pub fn a_killed_who_caller_leaves_no_helper_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(table, _) = started()
  let #(holder, caller, helper, _) =
    waiting_call(table:, within_ms: ask_support.beyond_the_test_ms)
  let gone = process.monitor(helper)
  process.kill(caller)
  let _reason =
    ask_support.ended(watched: gone, what: "the killed caller's helper to end")
  assert process.is_alive(holder)
  assert ask_support.resume_process(holder)
  // A call that runs out of time: its helper is ended, and a late answer reaches no one.
  // The limit may run out before the helper has sent, so the answer is taken first.
  let #(holder, caller, answered) = suspended_call(table:, within_ms: 50)
  assert open_wait.received(from: answered, what: "the call to time out")
    == Error(NoRowsInTime)
  list.each(mailbox_support.rows_callers(holder), fn(helper) {
    ask_support.ended(
      watched: process.monitor(helper),
      what: "the timed out call's helper to end",
    )
  })
  assert ask_support.resume_process(holder)
  // The table has taken what it was sent once it answers, and nothing of it waits for the caller.
  let _settled = mailbox_support.settled(holder)
  event_wait.until("nothing waits for the caller", fn() {
    mailbox_support.queued(caller) == 0
  })
}

pub fn look_up_gives_only_the_asked_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let table = process.new_name("who_table_test")
  let tree = ask_support.start_tree(who_table.supervised(table))
  let wanted = player(1, level: 10)
  let ids =
    int.range(from: 1, to: 5001, with: [], run: fn(ids, id) { [id, ..ids] })
  list.each(ids, fn(id) {
    let row =
      WhoRow(
        character_id: id,
        connection: ConnectionId(id),
        player: player(id, level: 10),
        hides: who_index.hides_nobody(),
        account_id: 1000 + id,
      )
    let assert Ok(Nil) =
      who_table.apply(name: table, from: process.self(), change: Put(row))
      as "the table is running"
    Nil
  })
  event_wait.until("the table to hold every row", fn() {
    case who_table.read_all(table) {
      Ok(rows) -> list.length(rows) == 5000
      Error(TableGone) -> False
    }
  })

  // The rows of the asked characters alone, in the order asked; 6000 has no row.
  let assert Ok(found) = who_table.look_up(table, 0, [7, 6000, 3])
  assert found.players == [player(7, level: 10), player(3, level: 10)]
  let asked = list.take(ids, 100)
  let assert Ok(hundred) = who_table.look_up(table, 0, asked)
  assert list.map(hundred.players, fn(player) { player.character_id }) == asked
  let assert Ok(none) = who_table.look_up(table, 0, [])
  assert none.players == []
  // By account too, and no account key is met by either read above.
  let assert Ok(by_account) =
    who_table.look_up_accounts(table, 0, [1007, 6000, 1003])
  assert by_account.players == [player(7, level: 10), player(3, level: 10)]

  // The table's start and age.
  assert none.start == found.start
  assert found.age_ms >= 0
  assert none.age_ms >= found.age_ms
  let #(other, _) = started()
  let assert Ok(second) = who_table.look_up(other, 0, [7])
  assert second.players == []
  assert second.start != found.start

  // Neither of the reads of every row gives the start's record as a row.
  let assert Ok(rows) = who_table.read_all(table)
  assert list.length(rows) == 5000
  let conditions =
    who.conditions(
      tables: game_connection_support.settings().tables,
      asker: wanted,
      request: WhoRequest(terms: [], group_values: []),
    )
  let assert Ok(selected) = who_table.select(table, 0, conditions)
  assert list.length(selected) == 5000

  // A table that is gone.
  assert who_table.look_up(process.new_name("who_table_never_started"), 0, [7])
    == Error(TableGone)
  process.kill(tree)
  event_wait.until("the table's process to end with its supervisor", fn() {
    process.named(table) == Error(Nil)
  })
  assert who_table.look_up(table, 0, [7]) == Error(TableGone)
}

@external(erlang, "ets", "new")
fn new_ets(
  name name: Name(Command(player)),
  options options: List(Atom),
) -> Dynamic

/// The table's process makes the table and then writes its start, and any process may read
/// between the two: that read finds no table, and the reader goes on.
pub fn a_look_up_before_the_start_is_written_finds_no_table_test() -> Nil {
  use <- owned_test.run(60_000)
  let table = process.new_name("who_table_test")
  let _made = new_ets(name: table, options: [atom.create("named_table")])
  assert who_table.look_up(table, 0, [7]) == Error(TableGone)
}

pub fn a_hidden_row_is_kept_from_its_asker_only_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(table, tree) = started()
  let kept_from = fn(id, hides) {
    WhoRow(..row(character: id, name: "p" <> int.to_string(id)), hides:)
  }
  let rows = [
    kept_from(
      1,
      who_index.Hides(invisible: False, ignored: dict.from_list([#(2, Nil)])),
    ),
    kept_from(3, who_index.Hides(invisible: True, ignored: dict.new())),
    row(character: 4, name: "p4"),
  ]
  list.each(rows, fn(row) {
    let assert Ok(Nil) =
      who_table.apply(name: table, from: process.self(), change: Put(row))
      as "the table is running"
    Nil
  })
  event_wait.until("the table to hold the rows", fn() {
    who_support.rows(table) == Ok(rows)
  })

  // Asker 2 is ignored by 1; 3 is invisible; a player's own row is never kept from it.
  [
    #(2, ["p4"], [1, 3]),
    #(5, ["p1", "p4"], [3]),
    #(1, ["p1", "p4"], [3]),
    #(3, ["p1", "p3", "p4"], []),
  ]
  |> list.each(fn(expected) {
    let #(asker, players, hidden) = expected
    let assert Ok(found) = who_table.look_up(table, asker, [1, 3, 4, 9])
    assert #(found.players, found.hidden) == #(players, hidden)
      as { "look_up as " <> int.to_string(asker) }
    let assert Ok(selected) = who_table.select(table, asker, [[]])
    assert list.sort(selected, string.compare) == players
      as { "select as " <> int.to_string(asker) }
    let assert Ok(by_account) =
      who_table.look_up_accounts(table, asker, [1001, 1003, 1004, 1009])
    assert #(by_account.players, by_account.hidden)
      == #(players, list.map(hidden, fn(id) { 1000 + id }))
      as { "look_up_accounts as " <> int.to_string(asker) }
  })

  process.kill(tree)
  event_wait.until("the table's process to end with its supervisor", fn() {
    process.named(table) == Error(Nil)
  })
  assert who_table.look_up(table, 2, [1]) == Error(TableGone)
  assert who_table.select(table, 2, [[]]) == Error(TableGone)
}

pub fn the_who_table_finds_a_row_by_account_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(table, tree) = started()
  let apply = fn(change) {
    let assert Ok(Nil) =
      who_table.apply(name: table, from: process.self(), change:)
      as "the table is running"
    Nil
  }
  // Characters 7 and 8 are of account 1, character 9 of account 2.
  let of = fn(account, character, name) {
    WhoRow(..row(character:, name:), account_id: account)
  }
  let old = of(1, 7, "Old")
  let new = of(1, 8, "New")
  let other = of(2, 9, "Other")
  // The table's own rows are waited for before a read by account, since a change reaches the
  // table after `apply` returns.
  let holds = fn(rows) {
    event_wait.until("the table to hold the rows", fn() {
      who_support.rows(table) == Ok(rows)
    })
  }
  let found = fn(accounts) {
    let assert Ok(found) = who_table.look_up_accounts(table, 0, accounts)
      as "the table is running"
    assert found.hidden == []
    found.players
  }

  assert found([1]) == []
  apply(Put(old))
  apply(Put(other))
  holds([old, other])
  assert found([2, 3, 1]) == ["Other", "Old"]

  // The account's newer row takes the key; the old row's removal, come late, leaves it.
  apply(Put(new))
  holds([old, new, other])
  assert found([1]) == ["New"]
  apply(Remove(character_id: 7))
  holds([new, other])
  assert found([1]) == ["New"]

  // The old connection sends its row again after the new one and then ends: the account has
  // no key until the new one's row is sent again.
  apply(Put(old))
  holds([old, new, other])
  assert found([1]) == ["Old"]
  apply(Remove(character_id: 7))
  holds([new, other])
  assert found([1]) == []
  apply(Put(new))
  event_wait.until("the key to name the new row", fn() { found([1]) == ["New"] })

  // No read of every row meets a key, and a select still finds every shown row.
  assert who_support.rows(table) == Ok([new, other])
  let assert Ok(selected) = who_table.select(table, 0, [[]])
  assert list.sort(selected, string.compare) == ["New", "Other"]

  process.kill(tree)
  event_wait.until("the table's process to end with its supervisor", fn() {
    process.named(table) == Error(Nil)
  })
  assert who_table.look_up_accounts(table, 0, [1]) == Error(TableGone)
}
