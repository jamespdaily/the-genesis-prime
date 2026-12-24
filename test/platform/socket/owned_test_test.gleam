//// A test's deadline warns and never fails (`owned_test.run`): a body that
//// passes it is waited for, and the warning names what is open. A deadline of
//// 0 ms is passed by any body, so each result is the same on any machine.

import genesis_prime/platform/socket/script
import genesis_prime_test
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import root/ask_support
import simplifile
import support/already_there
import support/database_support
import support/driven_time
import support/event_wait
import support/fixed_seed
import support/mailbox_support
import support/recording_support
import tools/open_wait
import tools/owned_test
import tools/test_shard

pub fn a_body_past_its_deadline_returns_its_value_test() -> Nil {
  use <- owned_test.run(10_000)
  assert owned_test.run(0, fn() { 7 }) == 7
    as "a body that passed its deadline is judged by its end, not by the time"
}

pub fn a_body_past_its_deadline_inside_a_wait_returns_its_value_test() -> Nil {
  use <- owned_test.run(10_000)
  let value =
    owned_test.run(0, fn() {
      open_wait.named(what: "a frame", wait: fn() { 7 })
    })
  assert value == 7 as "a wait open at the deadline does not fail the test"
}

pub fn a_crashed_body_still_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  let ended =
    ask_support.ended_running(fn() {
      owned_test.run(0, fn() { panic as "the planted crash of the body" })
    })
  assert string.starts_with(
    ask_support.panic_message(ask_support.raised(ended)),
    "the test body crashed: ",
  )
}

pub fn the_deadline_warning_names_the_open_waits_innermost_first_test() -> Nil {
  use <- owned_test.run(10_000)
  assert owned_test.deadline_warning(
      test_name: "m:f",
      timeout_ms: 5000,
      waiting: ["inner", "outer"],
    )
    == "check WARNING: test m:f passed its 5000 ms deadline while waiting for: inner > outer"
  assert owned_test.deadline_warning(
      test_name: "m:f",
      timeout_ms: 5000,
      waiting: [],
    )
    == "check WARNING: test m:f passed its 5000 ms deadline with no wait open"
}

pub fn the_build_warning_names_the_open_keys_test() -> Nil {
  use <- owned_test.run(10_000)
  assert owned_test.build_warning(test_name: "m:f", open: ["b", "a"])
    == "check WARNING: test m:f has a one-time build open past 30000 ms: a > b"
    as "build b opened inside build a, so the keys read outermost first"
}

/// The lines of a file `owned_test` writes, as the words each holds.
fn progress_lines(file: String) -> List(List(String)) {
  let assert Ok(text) = simplifile.read(file) as "the progress file reads"
  text
  |> string.split("\n")
  |> list.filter(fn(line) { line != "" })
  |> list.map(string.split(_, " "))
}

/// The file `./check` reads on a hang (`running_tests`): a test is listed with a
/// `start ID SECONDS module:function` line when it begins and an `end ID` line
/// when it ends, so a start with no end is a test still running.
pub fn a_test_is_listed_from_its_start_to_its_end_test() -> Nil {
  use <- owned_test.run(10_000)
  use folder <- recording_support.in_folder
  let file = folder <> "/running"
  owned_test.run_listed_in(
    progress_file: Some(file),
    timeout_ms: 10_000,
    body: fn() {
      let assert [["start", _, seconds, name]] = progress_lines(file)
        as "while the body runs, one line holds its start"
      assert name
        == "platform@socket@owned_test_test:a_test_is_listed_from_its_start_to_its_end_test"
        as "the line names the test's module and function"
      assert int.parse(seconds) != Error(Nil)
        as "the line holds the seconds of the wall clock"
    },
  )
  let assert [["start", id, _, _], ["end", ended]] = progress_lines(file)
    as "after the body, an end line follows the start"
  assert id == ended as "and carries the start's id"
}

/// A body that crashes is gone when the test ends, so it is not left listed as running.
pub fn a_test_whose_body_crashed_is_listed_as_ended_test() -> Nil {
  use <- owned_test.run(10_000)
  use folder <- recording_support.in_folder
  let file = folder <> "/running"
  let ended =
    ask_support.ended_running(fn() {
      owned_test.run_listed_in(
        progress_file: Some(file),
        timeout_ms: 10_000,
        body: fn() { panic as "the planted crash of the body" },
      )
    })
  assert string.starts_with(
    ask_support.panic_message(ask_support.raised(ended)),
    "the test body crashed: ",
  )
  let assert [["start", id, _, _], ["end", ended]] = progress_lines(file)
    as "the crashed test has its end line"
  assert id == ended
}

/// The lines of the progress file as the words each holds; none while the file is
/// not there yet.
fn progress_lines_so_far(file: String) -> List(List(String)) {
  case simplifile.read(file) {
    Ok(_) -> progress_lines(file)
    Error(simplifile.Enoent) -> []
    Error(other) ->
      panic as { "the progress file failed to read: " <> string.inspect(other) }
  }
}

/// unitest ends a test at its limit by killing the test's own process, which then
/// writes nothing: the file must still show the test ended, or `./check` lists it as
/// running until its wall cap.
pub fn a_test_the_runner_killed_is_listed_as_ended_test() -> Nil {
  use <- owned_test.run(10_000)
  use folder <- recording_support.in_folder
  let file = folder <> "/running"
  let test_process =
    process.spawn_unlinked(fn() {
      owned_test.run_listed_in(
        progress_file: Some(file),
        timeout_ms: 10_000,
        body: fn() { process.sleep_forever() },
      )
    })
  event_wait.until("the killed test's start line to be written", fn() {
    list.length(progress_lines_so_far(file)) == 1
  })
  process.kill(test_process)
  event_wait.until("the killed test's end line to be written", fn() {
    list.length(progress_lines_so_far(file)) == 2
  })
  let assert [["start", id, _, _], ["end", ended]] = progress_lines(file)
    as "a killed test has one start line and one end line"
  assert id == ended as "and the end line carries the start's id"
}

/// `./check` judges a test by its own time, which `owned_test` writes to the file
/// `GENESIS_TEST_TIME_FILE` names: a line `module function milliseconds`. A shared build is no
/// part of it, so a rerun of a test alone is not charged for one. The runner's limit does count a
/// build, so a run that names a test of a module whose builds no part's phase makes, makes them
/// before the runner starts.
pub fn the_own_time_of_a_test_leaves_out_a_shared_build_test() -> Nil {
  // Deadline: a planted build of 3 s and 100 ms of the body's own work.
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let file = folder <> "/times"
  let key = "owned_test_own_time " <> folder
  owned_test.run_from(
    get: fn(variable) {
      case variable {
        "GENESIS_TEST_TIME_FILE" -> Ok(file)
        _ -> Error(Nil)
      }
    },
    timeout_ms: 30_000,
    body: fn() {
      database_support.once(key, fn() { ask_support.let_pass(ms: 3000) })
      ask_support.let_pass(ms: 100)
    },
  )
  let assert [[module, function, milliseconds]] = progress_lines(file)
    as "the test has one line"
  assert #(module, function)
    == #(
      "platform/socket/owned_test_test",
      "the_own_time_of_a_test_leaves_out_a_shared_build_test",
    )
    as "named as the runner's report names it"
  let assert Ok(own) = int.parse(milliseconds) as "a number of milliseconds"
  assert own >= 100 && own < 3000
    as "the body's own work is counted and the build inside it is left out"
  owned_test.run_from(
    get: fn(_variable) { Error(Nil) },
    timeout_ms: 30_000,
    body: fn() { Nil },
  )
  assert list.length(progress_lines(file)) == 1
    as "without the variable nothing is written"
  assert genesis_prime_test.ahead_phases([
      "--tag", "world_data", "--test", "root/spell_sweep_wire_test.a_test",
      "--test", "root/spell_sweep_wire_test.another_test", "--test",
      "tools/import_retail_giver_test.a_test",
    ])
    == ["world_data", "spell_sweep_wire", "retail_giver_real"]
    as "a run that names a test of a module with shared builds of its own makes each of them once, after its tag's"
  assert genesis_prime_test.ahead_phases([
      "--test", "tools/import_retail_record_test.a_test",
    ])
    == []
    as "and none for a module without them"
}

/// The scripts of a driven clock, which a listener's seeded scripts wrap.
fn system_scripts() -> script.Scripts {
  ask_support.driven_scripts(driven_time.new())
}

/// Takes two scripts from the sts listener's seeded scripts and one from the game's,
/// then crashes, and returns the end of the panic message a run under `salt` gives.
fn failure_report_under(salt salt: String) -> String {
  let ended =
    ask_support.ended_running(fn() {
      owned_test.run_under_salt(salt:, timeout_ms: 10_000, body: fn() {
        let sts = fixed_seed.scripts(listener: "sts", over: system_scripts())
        let game = fixed_seed.scripts(listener: "game", over: system_scripts())
        let assert Ok(_) = sts()
        let assert Ok(_) = game()
        let assert Ok(_) = game()
        panic as "the planted crash of the body"
      })
    })
  let message = ask_support.panic_message(ask_support.raised(ended))
  let assert Ok(#(_reason, report)) =
    string.split_once(message, "\nthe seeds of the connections of ")
    as "the failure ends with the seeds' report"
  "the seeds of the connections of " <> report
}

pub fn a_crashed_bodys_failure_names_the_seeds_its_listeners_were_given_test() -> Nil {
  use <- owned_test.run(60_000)
  // The body is written in `failure_report_under`, which is the name the report gives.
  let name = "platform@socket@owned_test_test:failure_report_under"
  // Each row: the salt, the line that names it, the command that repeats the run,
  // and the seeds of the sts connection 1, the game connections 1 and 2 (SHA-256 of
  // their parts, by Python's hashlib).
  let rows = [
    #(
      "b",
      "GENESIS_TEST_SEED_SALT: b",
      "GENESIS_TEST_SEED_SALT=b gleam test -- test/platform/socket/owned_test_test.gleam",
      [
        "143E42B67CD786C6DBE67708CD3CCB1009543F58922A183D4315F1AA705C8E8A",
        "059ABDD4E37522E4A6A08960CC9EE9A7AFBB2B1D725B2EF6FD14CC690573AAF8",
        "4F9E1EF9153AA69D6F07F8133B184EB981C58B16EF49C73FF7C995C37B820172",
      ],
    ),
    #(
      "",
      "GENESIS_TEST_SEED_SALT: unset",
      "gleam test -- test/platform/socket/owned_test_test.gleam",
      [
        "B5CC031931A8F9F776AFA3AA3C185FAC7B4EAAD339FC4A24F515C9246B37B2B4",
        "29E8EFA21B4C4CC33BD1BF4C0DF21DAD433F430518F63F61FFB356754BB98E8E",
        "37081A194AA2AE982F1AC671D0E264CB3511B70E31F570E36DB6932165CB9A32",
      ],
    ),
  ]
  use #(salt, salt_line, repeat, seeds) <- list.each(rows)
  let assert [sts_1, game_1, game_2] = seeds
  assert failure_report_under(salt:)
    == string.join(
      [
        "the seeds of the connections of " <> name <> ":",
        "  " <> salt_line,
        "  seed name: none",
        "  repeat it: " <> repeat,
        "connection 1 of the sts listener: " <> sts_1,
        "connection 1 of the game listener: " <> game_1,
        "connection 2 of the game listener: " <> game_2,
      ],
      "\n",
    )
    as {
      "salt "
      <> salt
      <> ": the report names the salt, the seed name, the command that repeats the run and each seed in the order issued"
    }
}

pub fn a_run_leaves_its_owners_mailbox_as_it_was_test() -> Nil {
  use <- owned_test.run(60_000)
  let before = mailbox_support.queued(process.self())
  owned_test.run_under_salt(salt: "s", timeout_ms: 10_000, body: fn() { Nil })
  assert mailbox_support.queued(process.self()) == before
    as "a body that returns leaves nothing in the mailbox of the process that ran it, its end included"
  let scripts =
    owned_test.run_under_salt(salt: "s", timeout_ms: 10_000, body: fn() {
      let scripts = fixed_seed.scripts(listener: "game", over: system_scripts())
      let assert Ok(_) = scripts()
      scripts
    })
  let after_a_body_that_took_one = mailbox_support.queued(process.self())
  assert after_a_body_that_took_one == before
    as "a seed issued inside the body adds no message to the mailbox of the process that ran it"
  let assert Ok(_) = scripts()
    as "a script issued after the body returned is still handed out"
  assert mailbox_support.queued(process.self()) == after_a_body_that_took_one
    as "a seed issued after the body returned is told to nothing"
}

@external(erlang, "owned_test_ffi", "run_unless_skipped")
fn skipped_or_returned(body: fn() -> a) -> Result(a, Nil)

pub fn a_test_outside_the_shard_is_reported_skipped_and_runs_no_body_test() -> Nil {
  use <- owned_test.run(10_000)
  let module = "platform/socket/owned_test_test"
  let own = test_shard.owner(module:, count: 3)
  let other = own % 3 + 1
  let before = mailbox_support.queued(process.self())
  let reached = process.new_subject()
  let outside =
    skipped_or_returned(fn() {
      owned_test.run_in_shard(
        shard: Some(#(other, 3)),
        timeout_ms: 10_000,
        body: fn() {
          process.send(reached, "the body ran")
          7
        },
      )
    })
  assert outside == Error(Nil)
    as "a test of another shard ends as unitest's skip, which the runner reports"
  assert mailbox_support.queued(process.self()) == before
    as "the body of a test outside the shard never ran: it sent nothing"
  let inside =
    skipped_or_returned(fn() {
      owned_test.run_in_shard(
        shard: Some(#(own, 3)),
        timeout_ms: 10_000,
        body: fn() {
          process.send(reached, "the body ran")
          7
        },
      )
    })
  assert inside == Ok(7) as "a test of the shard runs and returns"
  assert mailbox_support.queued(process.self()) == before + 1
    as "the body of a test inside the shard ran once"
  assert already_there.message(
      from: reached,
      because: "the body sent it before it returned, and the caller took the end after",
    )
    == "the body ran"
  let none =
    skipped_or_returned(fn() {
      owned_test.run_in_shard(
        shard: option.None,
        timeout_ms: 10_000,
        body: fn() { 8 },
      )
    })
  assert none == Ok(8) as "a run with no shard runs every test"
}
