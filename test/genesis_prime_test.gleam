import argv
import code_rule/repository
import envoy
import gleam/bool
import gleam/int
import gleam/io
import gleam/list
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import shared/creature/spawn_support
import support/character_tables
import support/client_tables
import support/database_support
import support/fixed_seed
import support/fixture_tables
import support/item_sweep_support
import support/literal_area
import support/module_preload
import support/quest_walk_support
import support/retail_giver_support
import support/spell_sweep_support
import support/spell_tables
import support/world_content_support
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
/// The tests tagged `real_process` (each starts a node, a script or a build) are
/// skipped the same way with `GENESIS_TEST_SKIP_REAL_PROCESS=1`, and `./check` runs
/// them in a run of their own beside the other tests, two at a time
/// (`gleam test -- --tag real_process --workers 2`).
/// The tests tagged `bot_measure_exile` and `bot_measure_dominion` (a bot of each of the six rows
/// of that faction on a fresh server, the half-table held to its committed baseline rows) are
/// skipped the same way with `GENESIS_TEST_SKIP_BOT_MEASURE_EXILE=1` and
/// `GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION=1`, and `./check` runs each in its own part
/// (`gleam test -- --tag bot_measure_exile`, `--tag bot_measure_dominion`).
/// The tests tagged `spell_sweep` (a bot of each of the six classes casts every spell the class
/// can learn, and the server's answers are held to the committed baseline) are skipped the same
/// way with `GENESIS_TEST_SKIP_SPELL_SWEEP=1`, and `./check` runs them in its spell-sweep part
/// (`gleam test -- --tag spell_sweep`).
/// The tests tagged `vendor_sweep` (a bot beside each of the seven vendors buys and sells each
/// item the window lists, and the server's answers are held to the committed baseline) are
/// skipped the same way with `GENESIS_TEST_SKIP_VENDOR_SWEEP=1`, and `./check` runs them in its
/// vendor-sweep part (`gleam test -- --tag vendor_sweep`).
/// The tests tagged `item_sweep` (a bot gives itself each item the client gives a spell, uses it,
/// and the server's answers are held to the committed baseline) are skipped the same way with
/// `GENESIS_TEST_SKIP_ITEM_SWEEP=1`, and `./check` runs them in its item-sweep part
/// (`gleam test -- --tag item_sweep`).
/// The tests tagged `quest_walk` (a bot walks each quest the client's tables let a player start
/// on the fixture world, and its lines are held to the committed baseline) are skipped the same
/// way with `GENESIS_TEST_SKIP_QUEST_WALK=1`, and `./check` runs them in its quest-walk part
/// (`gleam test -- --tag quest_walk`).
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
/// With `GENESIS_TEST_SHARD=K/N`, a test of a module that shard K of N does not own is
/// skipped before its body starts (`owned_test.run`, `tools/test_shard`): `./check part
/// gleam-test K/N` sets it for its first run and its serial run, and `./check part
/// world-data K/N` for its run.
///
/// One file is run by unitest's positional filter (`gleam test -- test/a_test.gleam`,
/// or `test/a_test.gleam:LINE` for one test); `scripts/workflow/run_tests` runs the
/// tests of several files in one start, by name. The runner ends a test that passes 60 s
/// (`owned_test.runner_limit_ms`) and names it, with its file and line, in its report.
///
/// With `GENESIS_LITERAL_PEAK_FILE` set to a file, the run keeps the literal
/// allocator's highest carriers size in it (`literal_area`), which `./check`
/// reads when the run has ended.
pub fn main() -> Nil {
  let arguments = argv.load().arguments
  case envoy.get("GENESIS_LITERAL_PEAK_FILE") {
    Ok(file) -> literal_area.record_peak(into: file)
    Error(Nil) -> Nil
  }
  warm_up_phase("fixtures", fn() {
    let _plans = spell_tables.fixture_plans()
    Nil
  })
  case runs_chosen_tests(arguments) {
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
  list.each(ahead_phases(arguments), run_ahead_phase)
  unitest.defaults()
  |> unitest.ignored_tags(skipped_tags(get: envoy.get, arguments:))
  |> unitest.timeout(duration.milliseconds(owned_test.runner_limit_ms))
  |> unitest.run
}

/// The one-time builds a run of one tag makes before the runner starts, as warm-up phases
/// named by the tag: the runner's limit (`owned_test.runner_limit_ms`) runs the whole time a
/// test is open, and a build a test pays for is thrown away when the runner ends that test, so
/// a build that takes most of the limit is made here, as a full run makes its tables, and each
/// test of the part then runs under the limit by its own work. The item sweep's run (the
/// items of every spell, 56 s alone), the spell sweep's run (every class's abilities and the
/// tiers it buys), the quest walk's (the fixture world's quests, about two minutes alone) and the
/// world content of the world-data part (210 s on a CI run, which the part's first test paid for)
/// are such builds. A run that names tests (`--test`, as `./check` does for the tests it runs
/// again alone) also makes the builds of their modules that no tag's phase makes (`module_builds`).
pub fn ahead_phases(arguments arguments: List(String)) -> List(String) {
  let tags = values_after(arguments, flag: "--tag")
  let modules =
    values_after(arguments, flag: "--test")
    |> list.filter_map(string.split_once(_, "."))
    |> list.map(fn(test_name) { test_name.0 })
  list.append(
    list.filter(
      ["item_sweep", "spell_sweep", "quest_walk", "world_data", "real_process"],
      list.contains(tags, _),
    ),
    list.filter_map(module_builds, fn(row) {
      case list.contains(modules, row.0) {
        True -> Ok(row.1)
        False -> Error(Nil)
      }
    }),
  )
}

/// The test modules whose tests share a build that no tag's phase makes, each with the phase that
/// makes it. A test run alone pays for such a build inside the runner's limit unless it is made
/// first.
const module_builds = [
  #("root/spell_sweep_wire_test", "spell_sweep_wire"),
  #("tools/import_retail_giver_test", "retail_giver_real"),
]

/// The argument after each `flag` of a run.
fn values_after(arguments: List(String), flag flag: String) -> List(String) {
  case arguments {
    [first, value, ..rest] if first == flag -> [
      value,
      ..values_after(rest, flag:)
    ]
    [_, ..rest] -> values_after(rest, flag:)
    [] -> []
  }
}

fn run_ahead_phase(phase: String) -> Nil {
  case phase {
    "item_sweep" ->
      warm_up_phase(phase, fn() {
        use <- bool.guard(when: !client_tables.present(), return: Nil)
        // The run's connections take seeds named after a test body; this build
        // has none, so the calling process is the body of the run's own name.
        fixed_seed.enter(
          name: "item_sweep_run",
          salt: fixed_seed.salt(),
          log: fixed_seed.new_log(),
        )
        let _run = item_sweep_support.run_of_all()
        Nil
      })
    "spell_sweep" ->
      warm_up_phase(phase, fn() {
        use <- bool.guard(when: !client_tables.present(), return: Nil)
        // The sweep's connections take their seeds under the fixed name of
        // `spell_sweep_support.tiered_run_of` (`fixed_seed.under`), whatever name this body
        // has: the body is entered because `under` puts the calling body back after the run,
        // and a process with none has none to put back.
        fixed_seed.enter(
          name: "spell_sweep_run",
          salt: fixed_seed.salt(),
          log: fixed_seed.new_log(),
        )
        let _run =
          spell_sweep_support.tiered_run_of(
            faction_id: spell_sweep_support.gate_faction,
          )
        Nil
      })
    "quest_walk" ->
      warm_up_phase(phase, fn() {
        use <- bool.guard(when: !client_tables.present(), return: Nil)
        fixed_seed.enter(
          name: "quest_walk_run",
          salt: fixed_seed.salt(),
          log: fixed_seed.new_log(),
        )
        let _run = quest_walk_support.fixture_run()
        Nil
      })
    "world_data" ->
      warm_up_phase(phase, fn() {
        use <- bool.guard(when: !world_content_support.present(), return: Nil)
        fixed_seed.enter(
          name: "world_data_run",
          salt: fixed_seed.salt(),
          log: fixed_seed.new_log(),
        )
        let _selection = world_content_support.selection()
        Nil
      })
    "real_process" -> warm_up_phase(phase, build_the_real_process_tables)
    "spell_sweep_wire" ->
      warm_up_phase(phase, fn() {
        use <- bool.guard(when: !client_tables.present(), return: Nil)
        // As for the spell sweep's phase: the run takes its seeds under a fixed name of its
        // own, which puts the calling body back.
        fixed_seed.enter(
          name: "spell_sweep_wire_run",
          salt: fixed_seed.salt(),
          log: fixed_seed.new_log(),
        )
        list.each([166, spell_sweep_support.gate_faction], fn(faction_id) {
          let _run = spell_sweep_support.run_of(faction_id:)
          Nil
        })
      })
    "retail_giver_real" ->
      warm_up_phase(phase, fn() {
        use <- bool.guard(
          when: !client_tables.present()
            || !world_content_support.present()
            || !retail_giver_support.jabbithole_present(),
          return: Nil,
        )
        fixed_seed.enter(
          name: "retail_giver_real_run",
          salt: fixed_seed.salt(),
          log: fixed_seed.new_log(),
        )
        let _real = retail_giver_support.real()
        Nil
      })
    _ -> Nil
  }
}

/// What the real-process part's tests open: the run's database template, and the client's
/// server tables where the client's files are.
pub fn build_the_real_process_tables() -> Nil {
  let _shared = database_support.shared()
  use <- bool.guard(when: !client_tables.present(), return: Nil)
  let _tables = client_tables.shared()
  Nil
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

fn runs_chosen_tests(arguments: List(String)) -> Bool {
  list.any(arguments, fn(argument) {
    string.starts_with(argument, "--test")
    || string.starts_with(argument, "--tag")
  })
}

fn skipped_when_set(
  get: fn(String) -> Result(String, Nil),
  variable variable: String,
  tag tag: String,
) -> List(String) {
  case get(variable) {
    Ok("1") -> [tag]
    _ -> []
  }
}

/// The tags the first run skips: the tag of each skip setting that is set to 1, and
/// `planted_hang` always (the fixture of the test that a hung test is ended runs only
/// when that tag is asked for). A run that asks for a tag or a test by name skips none.
pub fn skipped_tags(
  get get: fn(String) -> Result(String, Nil),
  arguments arguments: List(String),
) -> List(String) {
  case runs_chosen_tests(arguments) {
    True -> []
    False ->
      list.flat_map(skip_settings, fn(setting) {
        skipped_when_set(get, variable: setting.0, tag: setting.1)
      })
      |> list.append(["planted_hang"])
  }
}

/// The skip setting of each tag, in the order the tags are listed.
const skip_settings = [
  #("GENESIS_TEST_SKIP_SERIAL", "serial"),
  #("GENESIS_TEST_SKIP_WORLD_DATA", "world_data"),
  #("GENESIS_TEST_SKIP_REAL_PROCESS", "real_process"),
  #("GENESIS_TEST_SKIP_BOT_MEASURE_EXILE", "bot_measure_exile"),
  #("GENESIS_TEST_SKIP_BOT_MEASURE_DOMINION", "bot_measure_dominion"),
  #("GENESIS_TEST_SKIP_CLIENT_ROWS", "client_rows"),
  #("GENESIS_TEST_SKIP_REAL_TABLES", "real_tables"),
  #("GENESIS_TEST_SKIP_SPELL_SWEEP", "spell_sweep"),
  #("GENESIS_TEST_SKIP_VENDOR_SWEEP", "vendor_sweep"),
  #("GENESIS_TEST_SKIP_ITEM_SWEEP", "item_sweep"),
  #("GENESIS_TEST_SKIP_QUEST_WALK", "quest_walk"),
]

pub fn a_run_of_the_item_sweep_tag_builds_its_sweep_before_the_runner_starts_test() -> Nil {
  use <- owned_test.run(5000)
  assert ahead_phases(["--tag", "item_sweep", "--no-color"]) == ["item_sweep"]
    as "the item sweep's one-time build is made before the runner's limit starts counting"
  assert ahead_phases(["--no-color"]) == []
    as "the first run builds no sweep ahead"
  assert ahead_phases(["--tag", "serial"]) == []
    as "another tag's run builds none"
  assert ahead_phases(["--tag", "world_data"]) == ["world_data"]
    as "the world-data part's world content is built before the runner's limit starts counting"
  assert ahead_phases(["--tag", "vendor_sweep"]) == []
    as "the other sweeps' runs build none"
  assert ahead_phases(["--tag", "quest_walk"]) == ["quest_walk"]
    as "the quest walk's run of the fixture world's quests takes more than the runner's limit, so it is made before the limit starts counting"
  assert ahead_phases(["--test", "a/b_test.c_test"]) == []
    as "a run of one test by name builds none"
  assert ahead_phases(["--tag", "real_process"]) == ["real_process"]
    as "the real-process part's tables are built before the runner's limit starts counting, because the opening test paid 22.7 s of builds inside its 60 s on the failed run"
  assert ahead_phases(["--tag", "bot_measure_exile"]) == []
    as "the bot measure's run builds none of the real-process part's tables"
}

pub fn the_skip_settings_still_skip_their_tags_in_the_first_run_and_not_under_a_tag_run_test() -> Nil {
  use <- owned_test.run(5000)
  let all_set = fn(_variable) { Ok("1") }
  let none_set = fn(_variable) { Error(Nil) }
  assert skipped_tags(get: all_set, arguments: [])
    == list.append(list.map(skip_settings, fn(row) { row.1 }), ["planted_hang"])
    as "each setting set to 1 skips its tag in the first run, and the planted hang is always skipped"
  assert skipped_tags(get: none_set, arguments: []) == ["planted_hang"]
    as "no setting skips only the planted hang"
  list.each(skip_settings, fn(row) {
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
  let only_real_process = fn(variable) {
    case variable {
      "GENESIS_TEST_SKIP_REAL_PROCESS" -> Ok("1")
      _ -> Error(Nil)
    }
  }
  assert skipped_tags(get: only_real_process, arguments: [])
    == ["real_process", "planted_hang"]
    as "GENESIS_TEST_SKIP_REAL_PROCESS set to 1 skips real_process, the tag of the tests that start a real process"
  assert skipped_tags(get: all_set, arguments: ["--tag", "serial"]) == []
    as "a run of a tag runs it whatever its setting, which is how each part of ./check runs its tag"
  assert skipped_tags(get: all_set, arguments: ["--tag", "planted_hang"]) == []
    as "the planted hang runs when its tag is asked for"
  assert skipped_tags(get: all_set, arguments: ["--test", "a/b_test.c_test"])
    == []
    as "a run of a test by name skips no tag"
}

pub fn the_real_process_phase_builds_the_tables_the_opening_test_asks_for_test() -> Nil {
  // Deadline: the phase builds the run's database template and the client's tables, 8.3 s and
  // 14.4 s on the failed CI run; the runner's own limit counts the build, this deadline does not.
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  build_the_real_process_tables()
  assert database_support.built("shared")
    as "the run's database template is built before the opening test opens it"
  assert database_support.built("client_tables")
    as "the client's server tables are built before the opening test opens them"
}
