//// The who supervisor's tree, started as the server starts it (`server.who`) with the
//// sessions' connection registry beside it. Expected values come from the tree's contract in the
//// doc comment of `genesis_prime/root/server`: the table lives under the supervisor and outlives
//// a crash of the index, the restarted index reads its rows back and watches them, a crash of
//// the table restarts the index with no rows, and a supervisor past its restart limit ends alone
//// and its sibling stays. A stand-in connection is a process that joins the registry under a
//// connection id, as the connection shell does, and the index is told as a connection tells it.

import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/socket/exchange.{AskGame} as _
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/step.{
  type ConnectionStep, ConnectionId, TimerId,
}
import genesis_prime/platform/who_index.{type WhoRow, Enter, Exit, WhoRow}
import genesis_prime/platform/who_table
import genesis_prime/root/server
import genesis_prime/shared/chat/who.{type WhoPlayer}
import genesis_prime/unit/exchange.{type Request, TellWhoIndex}
import gleam/dict
import gleam/erlang/process.{type Pid}
import gleam/list
import gleam/otp/static_supervisor as supervisor
import gleam/result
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

fn row(
  character character: Int,
  connection connection: Int,
  name name: String,
) -> WhoRow(WhoPlayer) {
  WhoRow(
    character_id: character,
    connection: ConnectionId(connection),
    player: who_support.player(character:, name:),
    hides: who_index.hides_nobody(),
    account_id: 1000 + character,
  )
}

/// The server's settings, and a tree that holds the connection registry and then the who
/// supervisor, as the server's tree orders them, ended with the test. The tree's pid is given.
fn started() -> #(server.Settings, Pid) {
  started_on(driven_time.new())
}

/// `started`, on a clock the test drives.
fn started_on(time: driven_time.Time) -> #(server.Settings, Pid) {
  let settings = login_support.servers_settings_on(time:)
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.restart_tolerance(intensity: 10, period: 5)
    |> supervisor.add(registry.supervised(settings.registry))
    |> supervisor.add(server.who(settings))
    |> supervisor.start
    as "the tree started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  #(settings, tree.pid)
}

/// A process that is the connection `id` in the registry and does nothing else.
fn connection(settings settings: server.Settings, id id: Int) -> Pid {
  let ready = process.new_subject()
  let pid =
    process.spawn_unlinked(fn() {
      registry.join(registry: settings.registry, connection: ConnectionId(id))
      process.send(ready, Nil)
      process.sleep_forever()
    })
  open_wait.received(
    from: ready,
    what: "the stand-in connection to join the registry",
  )
  pid
}

fn tell(
  settings settings: server.Settings,
  message message: who_index.Message(WhoPlayer),
) -> Nil {
  let assert Ok(_) =
    service.send_by_name(name: settings.who.index, message: TellCall(message:))
    as "the who index is running"
  Nil
}

/// The names of the players the table gives for these accounts.
fn accounts(
  settings: server.Settings,
  ids: List(Int),
) -> Result(List(String), who_table.TableGone) {
  who_table.look_up_accounts(settings.who.table, 0, ids)
  |> result.map(fn(found) {
    list.map(found.players, fn(player) { player.name })
  })
}

pub fn a_crash_of_who_index_loses_no_rows_test() -> Nil {
  use <- owned_test.run(15_000)
  let #(settings, _) = started()
  let _first = connection(settings:, id: 1)
  let _second = connection(settings:, id: 2)
  let anna = row(character: 7, connection: 1, name: "Anna")
  let ben = row(character: 8, connection: 2, name: "Ben")
  tell(settings:, message: Enter(anna))
  tell(settings:, message: Enter(ben))
  event_wait.until("the table to hold both rows", fn() {
    who_support.rows(settings.who.table) == Ok([anna, ben])
  })
  let old = dashboard_coverage_support.holder(settings.who.index)
  process.kill(old)
  let _new = ask_support.await_new_pid(name: settings.who.index, not: old)
  assert who_support.rows(settings.who.table) == Ok([anna, ben])
    as "the table, which the index does not own, kept both rows"
  assert accounts(settings, [1007, 1008]) == Ok(["Anna", "Ben"])
    as "and their account keys"
  // The restarted index holds the rows it took back: an exit of Ben's connection removes his.
  tell(settings:, message: Exit(character_id: 8, connection: ConnectionId(2)))
  event_wait.until("the restarted index to remove Ben's row", fn() {
    who_support.rows(settings.who.table) == Ok([anna])
  })
  assert accounts(settings, [1007, 1008]) == Ok(["Anna"])
}

pub fn a_restarted_index_watches_the_rows_it_took_test() -> Nil {
  use <- owned_test.run(15_000)
  let #(settings, _) = started()
  let first = connection(settings:, id: 1)
  let _second = connection(settings:, id: 2)
  let anna = row(character: 7, connection: 1, name: "Anna")
  let ben = row(character: 8, connection: 2, name: "Ben")
  tell(settings:, message: Enter(anna))
  tell(settings:, message: Enter(ben))
  event_wait.until("the table to hold both rows", fn() {
    who_support.rows(settings.who.table) == Ok([anna, ben])
  })
  let old = dashboard_coverage_support.holder(settings.who.index)
  process.kill(old)
  let _new = ask_support.await_new_pid(name: settings.who.index, not: old)
  // Only the restarted index can remove the row now: the one that took it is dead.
  process.kill(first)
  event_wait.until(
    "the restarted index to remove the row of the ended connection",
    fn() { who_support.rows(settings.who.table) == Ok([ben]) },
  )
}

pub fn a_crash_of_who_table_restarts_the_index_with_no_rows_test() -> Nil {
  use <- owned_test.run(15_000)
  let #(settings, _) = started()
  let _first = connection(settings:, id: 1)
  let anna = row(character: 7, connection: 1, name: "Anna")
  tell(settings:, message: Enter(anna))
  event_wait.until("the table to hold the row", fn() {
    who_support.rows(settings.who.table) == Ok([anna])
  })
  let old_table = dashboard_coverage_support.holder(settings.who.table)
  let old_index = dashboard_coverage_support.holder(settings.who.index)
  process.kill(old_table)
  let _table =
    ask_support.await_new_pid(name: settings.who.table, not: old_table)
  let _index =
    ask_support.await_new_pid(name: settings.who.index, not: old_index)
  assert who_support.rows(settings.who.table) == Ok([])
    as "the rows were the table's, and the table was lost"
  // The restarted pair serves: a new login is put and read.
  let _second = connection(settings:, id: 2)
  let ben = row(character: 8, connection: 2, name: "Ben")
  tell(settings:, message: Enter(ben))
  event_wait.until("the restarted table to hold the new row", fn() {
    who_support.rows(settings.who.table) == Ok([ben])
  })
  // An account key comes back with its row: Ben's with the put, Anna's at the next resend.
  assert accounts(settings, [1007, 1008]) == Ok(["Ben"])
  tell(settings:, message: Enter(anna))
  event_wait.until("the table to hold both rows", fn() {
    who_support.rows(settings.who.table) == Ok([anna, ben])
  })
  assert accounts(settings, [1007, 1008]) == Ok(["Anna", "Ben"])
}

pub fn a_restarted_index_keeps_whom_a_row_hides_from_test() -> Nil {
  use <- owned_test.run(15_000)
  let #(settings, _) = started()
  let _first = connection(settings:, id: 1)
  let _second = connection(settings:, id: 2)
  let anna =
    WhoRow(
      ..row(character: 7, connection: 1, name: "Anna"),
      hides: who_index.Hides(
        invisible: False,
        ignored: dict.from_list([#(8, Nil)]),
      ),
    )
  let ben = row(character: 8, connection: 2, name: "Ben")
  tell(settings:, message: Enter(anna))
  tell(settings:, message: Enter(ben))
  event_wait.until("the table to hold both rows", fn() {
    who_support.rows(settings.who.table) == Ok([anna, ben])
  })
  let hidden_from_ben = fn() {
    who_table.look_up(settings.who.table, 8, [7])
    |> result.map(fn(found) { found.hidden })
  }
  let old = dashboard_coverage_support.holder(settings.who.index)
  process.kill(old)
  let _new = ask_support.await_new_pid(name: settings.who.index, not: old)
  assert hidden_from_ben() == Ok([7]) as "the rows stayed, with whom they hide"

  // A lost table comes back at the resend, with the row's part that says whom it hides from.
  let old_table = dashboard_coverage_support.holder(settings.who.table)
  let index = dashboard_coverage_support.holder(settings.who.index)
  process.kill(old_table)
  let _table =
    ask_support.await_new_pid(name: settings.who.table, not: old_table)
  let _index = ask_support.await_new_pid(name: settings.who.index, not: index)
  tell(settings:, message: Enter(anna))
  event_wait.until("the new table to hold the row again", fn() {
    who_support.rows(settings.who.table) == Ok([anna])
  })
  assert hidden_from_ben() == Ok([7])
}

pub fn a_who_supervisor_over_its_limit_ends_alone_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(settings, tree) = started()
  // The tree's children, in start order: the sibling that stands in for the store, then the
  // who supervisor.
  let assert [sibling, who_supervisor] =
    supervisor_children.in_start_order(tree)
    as "the registry and the who supervisor run"
  let ended = process.monitor(who_supervisor)
  // Five restarts in a minute are allowed (`server.who`); the sixth end is over the limit.
  list.each(list.repeat(Nil, times: 5), fn(_) {
    let old = dashboard_coverage_support.holder(settings.who.index)
    process.kill(old)
    let _new = ask_support.await_new_pid(name: settings.who.index, not: old)
    Nil
  })
  assert process.is_alive(who_supervisor)
    as "five restarts are within the limit"
  process.kill(dashboard_coverage_support.holder(settings.who.index))
  let _reason =
    ask_support.ended(
      watched: ended,
      what: "the who supervisor to end over its limit",
    )
  assert process.is_alive(sibling)
    as "the sibling is not the who supervisor's to end"
  assert process.is_alive(tree)
    as "the tree above it is not ended by a temporary child"
  assert process.named(settings.who.table) == Error(Nil)
    as "the who supervisor's own children ended with it"
  assert process.named(settings.who.index) == Error(Nil)
}

pub fn the_locate_finds_the_who_index_and_the_who_table_test() -> Nil {
  use <- owned_test.run(15_000)
  let settings = login_support.servers_settings_on(time: driven_time.new())
  assert server.locate(settings)(step.WhoIndex) == Error(Nil)
    as "no who supervisor runs"
  assert server.locate(settings)(step.WhoTable) == Error(Nil)
  let #(settings, tree) = started()
  let assert [_, who_supervisor] = supervisor_children.in_start_order(tree)
    as "the registry and the who supervisor run"
  let assert [table, index] = supervisor_children.in_start_order(who_supervisor)
    as "the who supervisor holds the table, then the index"
  assert server.locate(settings)(step.WhoTable) == Ok(table)
    as "the table is found by its name"
  assert server.locate(settings)(step.WhoIndex) == Ok(index)
    as "the index is found by its name"
}

/// The step's tells to the who index, sent as the connection's shell sends them.
fn delivered(
  settings settings: server.Settings,
  taken taken: ConnectionStep(Request),
) -> Nil {
  list.each(who_support.index_tells(taken), fn(message) {
    let assert Ok(Nil) =
      server.tell_the_who_index(
        settings.who.index,
        AskGame(TellWhoIndex(message:)),
      )
      as "the who index is running"
    Nil
  })
}

/// The zone of each row the table holds.
fn zones(settings settings: server.Settings) -> List(Int) {
  let assert Ok(rows) = who_support.rows(settings.who.table)
    as "the table is running"
  list.map(rows, fn(row) { row.player.world_zone_id })
}

pub fn an_index_killed_between_two_changes_is_right_within_one_period_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(settings, _) = started()
  let _player = connection(settings:, id: 1)
  let #(state, entry) = game_connection_support.entered()
  let assert [_] = who_support.index_tells(entry) as "the entry tells the row"
  delivered(settings:, taken: entry)
  event_wait.until("the table to hold the entry's zone", fn() {
    zones(settings:) == [6009]
  })
  // The index dies with the next change in its mailbox, so the change is lost.
  let old = dashboard_coverage_support.holder(settings.who.index)
  assert ask_support.suspend_process(old)
  let #(state, changed) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.zone_changed_message(old: 6009, new: 4961),
    )
  let assert [_] = who_support.index_tells(changed) as "the change is told"
  delivered(settings:, taken: changed)
  process.kill(old)
  let _new = ask_support.await_new_pid(name: settings.who.index, not: old)
  assert zones(settings:) == [6009] as "the change was lost with the index"
  // The next resend holds the newest row.
  let #(_, resent) =
    game_connection_support.fired_at(state:, timer: TimerId(23), ms: 61_000)
  delivered(settings:, taken: resent)
  event_wait.until("the table to hold the newest zone", fn() {
    zones(settings:) == [4961]
  })
}

pub fn a_camp_lost_with_the_index_is_off_the_list_after_the_wait_test() -> Nil {
  use <- owned_test.run(30_000)
  let time = driven_time.new()
  let #(settings, _) = started_on(time)
  let _player = connection(settings:, id: 1)
  let anna = row(character: 7, connection: 1, name: "Anna")
  tell(settings:, message: Enter(anna))
  event_wait.until("the table to hold the row", fn() {
    who_support.rows(settings.who.table) == Ok([anna])
  })
  // The index dies with the camp's `Exit` in its mailbox, and its connection lives on.
  let old = dashboard_coverage_support.holder(settings.who.index)
  assert ask_support.suspend_process(old)
  tell(settings:, message: Exit(character_id: 7, connection: ConnectionId(1)))
  process.kill(old)
  let new = ask_support.await_new_pid(name: settings.who.index, not: old)
  // The new index has taken `Started`, so its wait runs on the clock.
  let _started = mailbox_support.settled(new)
  assert who_support.rows(settings.who.table) == Ok([anna])
    as "the camp was lost with the index, so the row is still there"
  driven_time.advance(time:, ms: 120_000)
  let _written =
    mailbox_support.settled(dashboard_coverage_support.holder(
      settings.who.table,
    ))
  assert who_support.rows(settings.who.table) == Ok([])
    as "nobody told the row again, so it is gone"
}
