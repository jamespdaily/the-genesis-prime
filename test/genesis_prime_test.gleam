import argv
import code_rule/repository
import envoy
import gleam/bool
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import shared/creature/spawn_support
import simplifile
import support/character_tables
import support/chosen_tests
import support/client_tables
import support/fixture_tables
import support/literal_area
import support/module_preload
import support/spell_tables
import tools/owned_test
import unitest

/// Runs the tests. The tests tagged `serial` share a machine-wide resource (a
/// child node's epmd and ports), so they must not run beside each other: with
/// `GENESIS_TEST_SKIP_SERIAL=1` they are skipped, and `./check` runs them in a
/// second run of their own, one at a time (`gleam test -- --tag serial`). The
/// tests tagged `world_data` (a few real rows each) are skipped the same way with
/// `GENESIS_TEST_SKIP_WORLD_DATA=1`, and `./check` runs them in a run of its own
/// beside the other tests (`gleam test -- --tag world_data`). Those that also read a
/// whole file of the world database or the ground are skipped there unless
/// `GENESIS_WHOLE_DATA=1`, which the nightly workflow sets (`support/whole_data`).
/// The test tagged `real_start` (the real server's boot with a bot playing the
/// opening, most of a minute) is skipped the same way with
/// `GENESIS_TEST_SKIP_REAL_START=1`, and `./check` runs it in a run of its own
/// beside the other tests (`gleam test -- --tag real_start`).
/// The test tagged `bot_measure` (a bot of each of twelve rows on a fresh server, the table held
/// to its committed baseline) is skipped the same way with `GENESIS_TEST_SKIP_BOT_MEASURE=1`, and
/// `./check` runs it in its bot-measure part (`gleam test -- --tag bot_measure`).
/// The tests tagged `spell_sweep` (a bot of each of the six classes casts every spell the class
/// can learn, and the server's answers are held to the committed baseline) are skipped the same
/// way with `GENESIS_TEST_SKIP_SPELL_SWEEP=1`, and `./check` runs them in its spell-sweep part
/// (`gleam test -- --tag spell_sweep`).
/// The tests tagged `vendor_sweep` (a bot beside each of the seven vendors buys and sells each
/// item the window lists, and the server's answers are held to the committed baseline) are
/// skipped the same way with `GENESIS_TEST_SKIP_VENDOR_SWEEP=1`, and `./check` runs them in its
/// vendor-sweep part (`gleam test -- --tag vendor_sweep`).
/// The test tagged `client_rows` (the committed client rows against the client's
/// own tables) is skipped the same way with `GENESIS_TEST_SKIP_CLIENT_ROWS=1`, and
/// `./check` runs it in its client-suite part (`gleam test -- --tag client_rows`).
/// The tests tagged `real_tables` (the tests that read the client's whole tables, minutes
/// together) are skipped the same way with `GENESIS_TEST_SKIP_REAL_TABLES=1`, and `./check`
/// runs them in its real-tables part (`gleam test -- --tag real_tables`).
/// The coverage measure's tests are tagged `coverage` (`gleam test -- --tag
/// coverage`); no tag of theirs is skipped, so every test runs in some part of the
/// check.
///
/// A one-time build (`database_support.once`) never counts against a test's
/// deadline: `owned_test.run` stops the clock while its body is inside one, so
/// whichever test asks first does not pay for it. The client's spell plans are
/// built before the first test starts, and a full run does the same, before the
/// first test, for every module of the project and every other one-time build
/// that tests call, because that saves wall time: the builds run once, ahead of
/// tests that run side by side, instead of inside the first of them while the
/// rest of the suite takes the processors. Modules are loaded through one
/// process the first time anything calls them, which is not a one-time build,
/// so on a machine with more runnable work than cores the queue of first calls
/// ran past tests' 10 s deadlines (`module_preload`, about 0.8 s). The builds
/// are what the fixture's rows reach (`fixture_tables.reach`, about 3.4 s,
/// which reads every fixture table), the keys of the client's fact file
/// (`repository.fact_keys`, about 0.9 s), the repository's source tree
/// (`repository.sources`, about 0.2 s), the fixture's server tables
/// (`fixture_tables.shared`), the spell areas and server proxies built over
/// them, the content tables, the Virtual Battle Beast the load builds from the
/// rows (`spawn_support.loaded_beast`), and, where the client's files are on the
/// machine, the client's tables (`client_tables.shared`, about 2.7 s, and
/// `client_tables.every_table`, about 1.6 s more). A run of chosen tests
/// (`--test`, `--tag`) leaves them to the tests that need them: those runs hold
/// none or few of them, and run beside other runs, and the world-data run's
/// literal area is 60% of its region, which the modules' literals would
/// push toward the limit.
///
/// Each phase of the warm-up prints a line when it ends (`warm_up_phase`), so the
/// log of a run killed in it names the phase it was in.
///
/// With `GENESIS_TEST_DIRECTORY` set to a folder, unitest reads its tests from that
/// folder instead of `test`: `./check part gleam-test K/N` builds a folder of symlinks
/// to the files of shard K of N, and the first run and the serial run both read it.
///
/// With `GENESIS_TEST_FILES` set to test files separated by spaces
/// (`GENESIS_TEST_FILES="test/a_test.gleam test/b_test.gleam" gleam test`), one run
/// reads only those files, from a folder of links as a shard's is; a name that is
/// not a file ends the run at once, before the tables are warmed.
///
/// With `GENESIS_LITERAL_PEAK_FILE` set to a file, the run keeps the literal
/// allocator's highest carriers size in it (`literal_area`), which `./check`
/// reads when the run has ended.
pub fn main() -> Nil {
  let test_directory =
    shard_directory()
    |> result.lazy_or(fn() { chosen_test_directory(argv.load().arguments) })
    |> result.unwrap(unitest.default_options().test_directory)
  case envoy.get("GENESIS_LITERAL_PEAK_FILE") {
    Ok(file) -> literal_area.record_peak(into: file)
    Error(Nil) -> Nil
  }
  warm_up_phase("fixtures", fn() {
    let _plans = spell_tables.fixture_plans()
    Nil
  })
  case runs_chosen_tests(argv.load().arguments) {
    True -> Nil
    False -> {
      warm_up_phase("preload", module_preload.load_project)
      warm_up_phase("reach", fn() {
        let _reach = fixture_tables.reach()
        Nil
      })
      warm_up_phase("fact_records", fn() {
        let _fact_keys = repository.fact_keys()
        let _sources = repository.sources(under: ["src"])
        Nil
      })
      warm_up_phase("shared", fn() {
        let _fixture = fixture_tables.shared()
        Nil
      })
      warm_up_phase("tables", fn() {
        let _areas = spell_tables.fixture_areas()
        let _server_proxies = spell_tables.server_proxies()
        let _planted_plans = spell_tables.plans_with_server_proxies()
        let _content = character_tables.content_tables()
        let _beast = spawn_support.loaded_beast()
        warm_client_tables()
      })
    }
  }
  unitest.run(
    unitest.Options(
      ..unitest.default_options(),
      test_directory:,
      ignored_tags: list.append(
        ["planted_hang"],
        list.append(
          skipped_when_set("GENESIS_TEST_SKIP_SERIAL", tag: "serial"),
          list.flatten([
            skipped_when_set("GENESIS_TEST_SKIP_WORLD_DATA", tag: "world_data"),
            skipped_when_set("GENESIS_TEST_SKIP_REAL_START", tag: "real_start"),
            skipped_when_set(
              "GENESIS_TEST_SKIP_BOT_MEASURE",
              tag: "bot_measure",
            ),
            skipped_when_set(
              "GENESIS_TEST_SKIP_CLIENT_ROWS",
              tag: "client_rows",
            ),
            skipped_when_set(
              "GENESIS_TEST_SKIP_REAL_TABLES",
              tag: "real_tables",
            ),
            skipped_when_set(
              "GENESIS_TEST_SKIP_SPELL_SWEEP",
              tag: "spell_sweep",
            ),
            skipped_when_set(
              "GENESIS_TEST_SKIP_VENDOR_SWEEP",
              tag: "vendor_sweep",
            ),
          ]),
        ),
      ),
    ),
  )
}

/// The line a run prints when a warm-up phase ends, which the repeat job reads
/// (`scripts/workflow/repeat_tests.py`, `WARM_UP_MARK`) to name the phase a killed run was in.
pub fn warm_up_notice(
  phase phase: String,
  milliseconds milliseconds: Int,
) -> String {
  "warm-up done: " <> phase <> " after " <> int.to_string(milliseconds) <> " ms"
}

/// Runs one phase of the warm-up and prints its notice when it ends, so the log
/// of a run killed in the warm-up shows the phase it was in (the notices of the
/// one-time builds print only the slow ones, and the module preload prints none).
fn warm_up_phase(phase: String, work: fn() -> Nil) -> Nil {
  let started = timestamp.system_time()
  work()
  let took = timestamp.difference(started, timestamp.system_time())
  io.println(warm_up_notice(
    phase:,
    milliseconds: duration.to_milliseconds(took),
  ))
}

/// A warm-up notice names the phase that ended and how long it took.
pub fn a_warm_up_notice_names_its_phase_and_time_test() -> Nil {
  // Deadline: a string join, well under 1 ms; 5 s is far more than 3 times that.
  use <- owned_test.run(5000)
  assert warm_up_notice(phase: "preload", milliseconds: 3512)
    == "warm-up done: preload after 3512 ms"
}

fn warm_client_tables() -> Nil {
  use <- bool.guard(when: !client_tables.present(), return: Nil)
  let _server_tables = client_tables.shared()
  let _every_table = client_tables.every_table()
  Nil
}

/// The folder `GENESIS_TEST_DIRECTORY` names, when it is set to one.
fn shard_directory() -> Result(String, Nil) {
  case envoy.get("GENESIS_TEST_DIRECTORY") {
    Ok("") | Error(Nil) -> Error(Nil)
    Ok(directory) -> Ok(directory)
  }
}

fn runs_chosen_tests(arguments: List(String)) -> Bool {
  list.any(arguments, fn(argument) {
    string.starts_with(argument, "--test")
    || string.starts_with(argument, "--tag")
  })
}

/// The folder unitest reads its tests from when the run names test files: one
/// as an argument (`test/x_test.gleam` or `test/x_test.gleam:LINE`), the module
/// of `--test=a/x_test.name`, or several in `GENESIS_TEST_FILES`, separated by
/// spaces (`chosen_tests.files_named`; a run by `--tag` reads every file). unitest takes one file name as an argument and filters to it, so
/// several files are named in the variable and the run is given none: the
/// folder holds exactly those files (`chosen_tests`). A name that is not a file
/// ends the run before any test runs. Anything else gives `Error(Nil)`, and the
/// run reads the whole `test` folder.
fn chosen_test_directory(arguments: List(String)) -> Result(String, Nil) {
  let files =
    chosen_tests.files_named(
      arguments:,
      files_variable: result.unwrap(envoy.get("GENESIS_TEST_FILES"), ""),
    )
  use <- bool.guard(when: files == [], return: Error(Nil))
  let assert Ok(root) = simplifile.current_directory()
    as "the working directory is known"
  case chosen_tests.directory(files:, root:, into: "build/chosen_tests") {
    Ok(directory) -> Ok(directory)
    Error(chosen_tests.NoSuchFile(name:)) ->
      panic as { "the test file " <> name <> " is not a file under test/" }
    Error(chosen_tests.FolderFailed(reason:)) ->
      panic as {
        "the folder of the chosen test files could not be made: "
        <> simplifile.describe_error(reason)
      }
  }
}

fn skipped_when_set(variable: String, tag tag: String) -> List(String) {
  case envoy.get(variable) {
    Ok("1") -> [tag]
    _ -> []
  }
}

/// The tags the first run skips: the tag of each skip setting that is set to 1, and
/// `planted_hang` always (the fixture of the test that a hung test is ended runs only
/// when that tag is asked for). A run that asks for a tag or a test by name skips none.
pub fn skipped_tags(
  get _get: fn(String) -> Result(String, Nil),
  arguments _arguments: List(String),
) -> List(String) {
  []
}

pub fn the_skip_settings_still_skip_their_tags_in_the_first_run_and_not_under_a_tag_run_test() -> Nil {
  use <- owned_test.run(5000)
  let every_setting = [
    #("GENESIS_TEST_SKIP_SERIAL", "serial"),
    #("GENESIS_TEST_SKIP_WORLD_DATA", "world_data"),
    #("GENESIS_TEST_SKIP_REAL_START", "real_start"),
    #("GENESIS_TEST_SKIP_BOT_MEASURE", "bot_measure"),
    #("GENESIS_TEST_SKIP_CLIENT_ROWS", "client_rows"),
    #("GENESIS_TEST_SKIP_REAL_TABLES", "real_tables"),
    #("GENESIS_TEST_SKIP_SPELL_SWEEP", "spell_sweep"),
    #("GENESIS_TEST_SKIP_VENDOR_SWEEP", "vendor_sweep"),
  ]
  let all_set = fn(_variable) { Ok("1") }
  let none_set = fn(_variable) { Error(Nil) }
  assert skipped_tags(get: all_set, arguments: [])
    == list.append(list.map(every_setting, fn(row) { row.1 }), ["planted_hang"])
    as "each setting set to 1 skips its tag in the first run, and the planted hang is always skipped"
  assert skipped_tags(get: none_set, arguments: []) == ["planted_hang"]
    as "no setting skips only the planted hang"
  list.each(every_setting, fn(row) {
    let only_this = fn(variable) {
      case variable == row.0 {
        True -> Ok("1")
        False -> Error(Nil)
      }
    }
    assert skipped_tags(get: only_this, arguments: [])
      == [row.1, "planted_hang"]
      as { row.0 <> " set to 1 skips " <> row.1 }
    let zero = fn(_variable) { Ok("0") }
    assert skipped_tags(get: zero, arguments: []) == ["planted_hang"]
      as "a setting that is not 1 skips nothing"
  })
  assert skipped_tags(get: all_set, arguments: ["--tag", "serial"]) == []
    as "a run of a tag runs it whatever its setting, which is how each part of ./check runs its tag"
  assert skipped_tags(get: all_set, arguments: ["--tag", "planted_hang"]) == []
    as "the planted hang runs when its tag is asked for"
  assert skipped_tags(get: all_set, arguments: ["--test", "a/b_test.c_test"])
    == []
    as "a run of a test by name skips no tag"
}
