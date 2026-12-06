//// The server's own start, `genesis_prime.run`, on the client's real tables and a
//// fresh migrated database, in a node of its own (`real_start_node`), with a bot that
//// plays the opening of the tutorial inside it. A test that starts the server through
//// test support cannot see a term the real start reads and the real load does not
//// write; this one starts it as the play service does.
//// - The ready line names the number of tables the server loads
////   (`server_table.entries`), and is said only when the server serves.
//// - The opening's expected values are the client's own: Quest2 10513's three
////   places, 10527's hoverboard, finish line and projector, and 10518's first
////   beast, which `game_wire_quest_test`'s tutorial test gives in its chain ("Quest2's
////   chain from 10513"): 10513 and 10527 end in state 3 and 10518 begins in state 1
////   (opcode.0x35c.add_unaccepted); a press is confirmed (opcode.0x7fd) and the kill
////   marks the unit dead (opcode.0x88c); the kill makes 10518's first objective count
////   (opcode.0x35d).
//// - A table folder with no table ends the node with status 1 before its ready line
////   (`genesis_prime.load_tables`), the client's file named; this one needs no
////   client.
//// - A bot that cannot go on ends the node with status 1, and the report the test
////   fails with names the last wait the bot was in.
//// A node needs the client's tables, so the tests that play it skip where
//// `GENESIS_NO_CLIENT=1` (a fork's CI).
//// The boot test, which takes most of a minute, is tagged `real_start`: `./check`
//// runs it in a part of its own beside the other tests.

import data/world/terrain_support
import envoy
import genesis_prime/data/table/loader/store
import genesis_prime/platform/health/report.{type Report}
import genesis_prime/platform/health/tree.{type Counted}
import genesis_prime/root/table_loader/server_table
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/bool
import gleam/dict
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import load/load_player.{Account}
import pog
import root/real_start_node
import root/serving_node.{type Node}
import simplifile
import support/already_there
import support/client_tables
import support/content_support
import support/database_support
import support/event_wait
import support/fixed_seed
import support/recording_support
import tools/import_world_data
import tools/owned_test
import tools/table_folder
import unitest

/// The spawns the tutorial's opening needs and a migrated database does not hold: the
/// hoverboard and the projector of World 3460, with the beasts around them.
const spawn_fixture = "test/fixture/world_data_tutorial_path"

/// The start of the ready line after the number of tables: said only when the
/// server serves.
const ready_line_after_the_tables =
  " game tables and serves the STS login on port"

/// The ready line of a server that loaded all the tables the server reads.
fn ready_line() -> String {
  "the server loaded "
  <> int.to_string(list.length(server_table.entries()))
  <> ready_line_after_the_tables
}

/// Starts a node that runs the server on the tables in `tables`, on a migrated
/// database of its own that holds the bot's account and, when `spawns` is true, the
/// spawns of the tutorial's opening, and hands the node to `body`. `environment` is added to
/// the node's variables: a node that is not to record gives GENESIS_RECORD_DIR as empty, so
/// the test VM's own value is not the node's.
fn with_node(
  tables tables: String,
  spawns spawns: Bool,
  environment environment: List(#(String, String)),
  body body: fn(Node) -> a,
) -> a {
  let database = database_support.new_database(on: database_support.shared())
  let pool = content_support.connect(database:)
  load_player.seed(pool:, accounts: [
    Account(
      login_name: real_start_node.account_login_name,
      password: real_start_node.account_password,
      seed: real_start_node.account_seed,
      character_name: real_start_node.character_name,
    ),
  ])
  case spawns {
    True -> {
      let assert Ok(_) =
        import_world_data.import_spawns(db: pool, folder: spawn_fixture)
        as "the spawn fixture imports"
      Nil
    }
    False -> {
      // The migrations' 27 Daguns are the training world's one stored spawn; with it the
      // world would hold spawns and the content load would place the quest creatures
      // (`objective_spawn`), so the node's database holds none.
      let assert Ok(_) = pog.query("delete from spawn") |> pog.execute(pool)
        as "the migrations' spawns are removed"
      Nil
    }
  }
  use terrain <- with_terrain(
    tables:,
    rows: content_support.stored_spawns(database:),
  )
  let settings = database_support.settings()
  let password = case settings.password {
    option.Some(password) -> [#("PGPASSWORD", password)]
    option.None -> []
  }
  body(serving_node.start_node(
    "root@real_start_node",
    list.append(password, [
      #("PGHOST", settings.tcp_host),
      #("PGPORT", int.to_string(settings.port)),
      #("PGUSER", settings.user),
      #("PGDATABASE", database),
      #("GENESIS_TABLE_DIR", tables),
      #("GENESIS_TERRAIN_DIR", terrain),
      #("GENESIS_CLIENT_FILES_DIR", table_folder.client_files_path()),
      #("GENESIS_GAME_ADDRESS", "127.0.0.1"),
      #("GENESIS_REALM_NAME", "Boot"),
      ..environment
    ]),
  ))
}

/// The terrain folder the node reads: flat ground for every square a spawn of the database
/// stands in, over the client's World table, when the node runs on the client's tables;
/// an empty folder for a node that stops before it reads one.
fn with_terrain(
  tables tables: String,
  rows rows: List(Row),
  body body: fn(String) -> a,
) -> a {
  case tables == client_tables.folder() {
    True ->
      terrain_support.flat_folder_for(
        rows:,
        tables: client_tables.with_content_tables(),
        body:,
      )
    False -> terrain_support.planted_folder(files: [], body:)
  }
}

/// What a failed test says of a node that ended before it printed `wanted`: its exit
/// status, the last quest step its bot started (a step named by its quest number, as
/// `tutorial_bot` names them), the last three waits it named (the innermost is a frame
/// read, the ones before it say what the read was for), and its last lines. The node
/// has ended, so the exit status is read at once.
fn unreached_report(node node: Node, wanted wanted: String) -> String {
  let status = serving_node.await_exit(node)
  let lines = string.split(serving_node.output(node), "\n")
  let waits =
    list.filter(lines, fn(line) { string.starts_with(line, "step: ") })
  let quest_steps = list.filter(waits, is_a_quest_step)
  let seeds = list.filter(lines, string.starts_with(_, "seed "))
  "the node ended with status "
  <> int.to_string(status)
  <> " before it printed \""
  <> wanted
  <> "\"; the last quest step the bot started:\n"
  <> string.join(list.drop(quest_steps, list.length(quest_steps) - 1), "\n")
  <> "\nthe last waits the bot named:\n"
  <> string.join(list.drop(waits, list.length(waits) - 3), "\n")
  <> "\nthe seeds the node's listeners issued under "
  <> fixed_seed.salt_variable
  <> ": "
  <> fixed_seed.salt_shown(fixed_seed.test_salt())
  <> " (repeat it: "
  <> fixed_seed.repeat_command(
    name: fixed_seed.test_name(),
    salt: fixed_seed.test_salt(),
  )
  <> "):\n"
  <> string.join(seeds, "\n")
  <> "\nits last lines:\n"
  <> string.join(list.drop(lines, list.length(lines) - 25), "\n")
}

/// Whether a `step: ` line of the bot names a quest (`step: 10527: hoverboard ...`),
/// not a frame read or the entry.
fn is_a_quest_step(line: String) -> Bool {
  case
    string.split_once(string.drop_start(line, string.length("step: ")), ": ")
  {
    Ok(#(first, _)) -> result.is_ok(int.parse(first))
    Error(Nil) -> False
  }
}

/// Waits for the node to print `text`, and fails the test with the node's report when it
/// ends first.
fn expect_output(node node: Node, text text: String) -> Nil {
  use <- bool.guard(when: serving_node.await_output(node, text), return: Nil)
  panic as unreached_report(node:, wanted: text)
}

/// The numbers after `prefix` on each line of the output that starts with it.
fn numbers_after(output output: String, prefix prefix: String) -> List(String) {
  string.split(output, "\n")
  |> list.filter_map(fn(line) {
    case string.starts_with(line, prefix) {
      True -> Ok(string.trim(string.drop_start(line, string.length(prefix))))
      False -> Error(Nil)
    }
  })
}

/// Whether a printed count is a number above 0.
fn is_above_zero(count: String) -> Bool {
  case int.parse(count) {
    Ok(count) -> count > 0
    Error(Nil) -> False
  }
}

/// The variable that makes a node record, given empty: the node records nothing.
const not_recording = [#("GENESIS_RECORD_DIR", "")]

/// The report the health file holds now, none while the file is missing or is being written.
fn health_report(file file: String) -> option.Option(Report) {
  option.from_result(simplifile.read(file)) |> option.then(report.latest)
}

/// The counts of the five watched supervisors, in the report's order, when every one of them
/// answered in this report.
fn counts_of(report: Report) -> Result(List(Counted), Nil) {
  use entries <- result.try(option.to_result(report.tree, Nil))
  list.try_map(tree.all(), fn(key) {
    case dict.get(entries, key) {
      Ok(option.Some(counted)) -> Ok(counted)
      _ -> Error(Nil)
    }
  })
}

pub fn the_real_server_boots_and_a_bot_plays_the_opening_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_start")
  use <- unitest.guard(client_tables.present())
  use node <- with_node(
    tables: client_tables.folder(),
    spawns: True,
    environment: not_recording,
  )
  expect_output(node:, text: ready_line())
  expect_output(node:, text: "scenario passed")
  let printed = serving_node.output(node)
  let states = numbers_after(output: printed, prefix: "quest_state ")
  assert list.contains(states, "10513 3")
    as "opcode.0x35c: Quest2 10513 is told Completed"
  assert list.contains(states, "10527 3")
    as "opcode.0x35c: Quest2 10527 is told Completed"
  assert list.contains(states, "10518 1")
    as "opcode.0x35c: Quest2 10518 is told accepted, as the hoverboard's 10527 ends"
  let progress =
    numbers_after(output: printed, prefix: "quest_progress 10518 0 ")
  assert list.first(progress) == Ok("1")
    as "opcode.0x35d: the first kill counts for 10518's objective 0"
  // The run ends after the first slay step: one press strikes every unit in its area, so
  // that step may credit more than one kill, but no second step follows it.
  assert list.count(string.split(printed, "\n"), fn(line) {
      string.starts_with(line, "step: 10518: slay one of ")
    })
    == 1
    as "the bot stopped after one slay"
  let confirmed_casts =
    numbers_after(output: printed, prefix: "confirmed_casts ")
  assert confirmed_casts != [] && list.all(confirmed_casts, is_above_zero)
    as "opcode.0x7fd: a press is confirmed"
  let dead_units = numbers_after(output: printed, prefix: "dead_units ")
  assert dead_units != [] && list.all(dead_units, is_above_zero)
    as "opcode.0x88c: the kill marks a unit dead"
  serving_node.terminate(node)
  assert serving_node.await_exit(node) == 0
    as "SIGTERM ends the node with status 0, the bot still connected"
}

pub fn a_folder_with_no_tables_ends_the_node_before_its_ready_line_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("registry")
  use empty <- recording_support.in_folder
  use node <- with_node(
    tables: empty,
    spawns: False,
    environment: not_recording,
  )
  assert !serving_node.await_output(node, ready_line())
    as "the node ended without the ready line"
  let report = unreached_report(node:, wanted: ready_line())
  assert string.contains(report, "the node ended with status 1")
    as "the report names the exit status"
  let assert [first, ..] = server_table.entries()
  assert string.contains(report, store.file(first) <> ".tbl could not be read")
    as "the report holds the node's last lines, naming the first table file"
}

pub fn a_bot_that_cannot_go_on_names_its_last_step_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  use node <- with_node(
    tables: client_tables.folder(),
    spawns: False,
    environment: not_recording,
  )
  expect_output(node:, text: ready_line())
  assert !serving_node.await_output(node, "scenario passed")
    as "the bot cannot finish the opening on a database with no spawns"
  let report = unreached_report(node:, wanted: "scenario passed")
  assert string.contains(report, "the node ended with status 1")
    as "the report names the exit status"
  assert string.contains(
    report,
    "the last quest step the bot started:\nstep: 10527: press 73419, slot 2\n",
  )
    as report
  assert string.contains(report, "step: 0x262 of a unit of Creature2 73419")
    as report
  let salt_shown = case envoy.get("GENESIS_TEST_SEED_SALT") {
    Ok(value) if value != "" -> value
    Ok(_) | Error(Nil) -> "unset"
  }
  assert string.contains(
    report,
    "\nthe seeds the node's listeners issued under GENESIS_TEST_SEED_SALT: "
      <> salt_shown
      <> " (repeat it: ",
  )
    as report
  assert string.contains(
    report,
    "gleam test -- test/root/real_start_test.gleam)",
  )
    as report
  let assert Ok(#(_before, after_label)) =
    string.split_once(report, "\nseed connection 1 of the game listener: ")
    as report
  let digits = string.slice(after_label, 0, 64)
  let hex = string.to_graphemes("0123456789ABCDEF")
  assert string.length(digits) == 64
    && list.all(string.to_graphemes(digits), list.contains(hex, _))
    as "the report holds the node's seed for its game connection, 64 hex digits"
}

/// Source: `src/genesis_prime.gleam` (`run` fills `health` in and `start` installs the handler
/// after the two primary-filter calls: the one place both are reached, since `start` is
/// private) and `genesis_prime_step_runtime_ffi.erl:13-40` (the real server's two primary
/// filters, `progress_reports` and `crash_report_mailboxes`, and the primary level info). A
/// report whose `log` is not null is one whose coverage check held over those filters, so a
/// rename of `without_mailboxes` or a changed argument fails here. The dashboard is a
/// development tool, so the client has no say.
pub fn the_real_server_with_a_record_directory_writes_health_reports_that_count_through_its_registered_handler_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.tag("real_start")
  use <- unitest.guard(client_tables.present())
  use folder <- recording_support.in_folder
  use node <- with_node(
    tables: client_tables.folder(),
    spawns: True,
    environment: [
      #("GENESIS_RECORD_DIR", folder),
      #("GENESIS_PLAY_ACCOUNT", real_start_node.account_login_name),
      // The node inherits this test VM's variables, so a developer's own list of accounts to
      // keep would name accounts this database does not hold. The seeded account named
      // again adds none (`sitting.accounts_to_keep` drops repeats).
      #("GENESIS_RECORD_ACCOUNTS", real_start_node.account_login_name),
    ],
  )
  expect_output(node:, text: ready_line())
  let file = folder <> "/health.rec"
  let found = process.new_subject()
  event_wait.until("the node's first health report", fn() {
    case health_report(file:) {
      option.Some(first) -> {
        process.send(found, first)
        True
      }
      option.None -> False
    }
  })
  let assert Ok(first) =
    already_there.look(
      found,
      because: "the wait above sends the report in this process before it ends",
    )
    as "the report the wait found"
  assert option.is_some(first.log)
    as "the handler is registered and the logger's filters are the ones the server knows"
  assert option.is_some(first.tree)
    as "the report lists the five watched supervisors from its first tick, each counted or null"
  assert first.processes > 0 as "the node runs processes"
  assert first.memory_bytes > 0 as "the node holds memory"
  assert first.uptime_ms >= 0 as "the uptime is a number"
  assert case first.busy_share {
    option.None -> True
    option.Some(share) -> share >=. 0.0 && share <=. 1.0
  }
    as "the busy share is none or a share from 0.0 to 1.0"

  // The row of the tree: a later report holds the five supervisors answering, the creatures with
  // children (the spawns are on) and no restart among them.
  let counted = process.new_subject()
  event_wait.until(
    "a report with the five supervisors answering and the creatures counted",
    fn() {
      case health_report(file:) {
        option.Some(later) ->
          case counts_of(later) {
            Ok([_store, _writers, creatures, _units, _maps] as counts)
              if creatures.active > 0
            -> {
              process.send(counted, counts)
              True
            }
            _ -> False
          }
        option.None -> False
      }
    },
  )
  let assert Ok(counts) =
    already_there.look(
      counted,
      because: "the wait above sends the counts in this process before it ends",
    )
    as "the counts the wait found"
  assert list.map(counts, fn(entry) { entry.restarts }) == [0, 0, 0, 0, 0]
    as "no supervisor of the real node was restarted"
  serving_node.terminate(node)
  assert serving_node.await_exit(node) == 0
    as "SIGTERM ends the node with status 0"
}
