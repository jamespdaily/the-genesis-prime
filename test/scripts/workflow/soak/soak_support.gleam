//// Scenes for the tests of the soak launcher's shell scripts (`scripts/workflow/soak`): the
//// play service's scene (`play_service_support`: a planted `GENESIS_HOME`, fake tools, a run
//// through `/usr/bin/env -i` with a `PATH` of the fakes then `/usr/bin:/bin`) with the
//// launcher's own tools added as copies of the same fake (`play_service_fake_tool.sh`): `createdb`,
//// `dropdb`, `git`, `gleam`, `erl`, `psql` and `launchctl`, and the repository's migration script as
//// `migrate`. The real `lib.sh` is planted where the installer puts it, so the launcher
//// sources the code the play service runs.
////
//// A launcher that ends by itself is run to its end (`run`); one that runs until something
//// stops it is run in a process of its own, and the test plants the live lock when the
//// state it waits for has come (`run_until_stopped`), so no test waits a real time.

import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/string
import scripts/workflow/play_service/play_service_support.{
  type Ran, type Scene, Answer, Ran,
} as support
import shellout
import simplifile
import support/event_wait
import support/number_support

/// The launcher, as the repository holds it.
pub const launcher = "scripts/workflow/soak/run.sh"

/// The installer, as the repository holds it.
pub const installer = "scripts/workflow/soak/install.sh"

/// The run's folder name; every row runs under it.
pub const run_id = "run1"

/// The source database env.sh names in a scene.
pub const source_database = "scratch_source"

/// The ready line a server prints (`genesis_prime.run`'s `say`).
pub const ready_line =
  "the server loaded 10 game tables and serves the STS login on port 16600\n"

/// Runs the body with a soak scene of its own, removed afterwards: the play service's scene,
/// the soak tools, the planted files of an installed launcher, and every tool answering as if
/// it succeeded and printed nothing (the lsof of a free port exits 1 and prints nothing). The
/// server (`erl`) and the bots (`gleam` of the sitting bot) are not planted: a row plants them.
pub fn with_soak_scene(body body: fn(Scene) -> a) -> a {
  use scene <- support.with_scene
  let assert Ok(tool) =
    simplifile.read(
      "test/scripts/workflow/play_service/play_service_fake_tool.sh",
    )
    as "the fake tool's script is in the repository"
  list.each(
    [
      "createdb",
      "dropdb",
      "git",
      "gleam",
      "erl",
      "launchctl",
      "migrate",
      "psql",
    ],
    fn(name) {
      let path = scene.fakes <> "/" <> name
      let assert Ok(Nil) = simplifile.write(path, tool)
      let assert Ok(Nil) = simplifile.set_permissions_octal(path, 0o755)
    },
  )
  plant_env(scene:, text: env_text(source: True, near: True))
  let assert Ok(lib) = simplifile.read("scripts/workflow/play_service/lib.sh")
  support.plant_home_file(scene:, name: "play-service/bin/lib.sh", text: lib)
  support.plant_home_file(
    scene:,
    name: "dev-postgres-ipv4-password",
    text: "planted-not-a-password\n",
  )
  support.plant_home_file(
    scene:,
    name: "soak/config.sh",
    text: "remote='https://github.com/example/repository.git'\nrepository='example/repository'\n",
  )
  let assert Ok(environment) = simplifile.read("scripts/setup/environment.sh")
  support.plant_home_file(
    scene:,
    name: "soak/repository/scripts/setup/environment.sh",
    text: environment,
  )
  let migration =
    scene.home <> "/soak/repository/scripts/data/apply_migrations.sh"
  support.plant_home_file(
    scene:,
    name: "soak/repository/scripts/data/apply_migrations.sh",
    text: "#!/bin/bash\nexec \"$FAKE_DIR/migrate\" \"$@\"\n",
  )
  let assert Ok(Nil) = simplifile.set_permissions_octal(migration, 0o755)
  let settings =
    scene.home <> "/soak/repository/scripts/data/database_settings.sh"
  support.plant_home_file(
    scene:,
    name: "soak/repository/scripts/data/database_settings.sh",
    text: "#!/bin/bash\necho \"alter database \\\"$2\\\" set search_path=public, account, \\\"character\\\", content, migration;\"\n",
  )
  let assert Ok(Nil) = simplifile.set_permissions_octal(settings, 0o755)
  list.each(
    [
      "createdb",
      "dropdb",
      "migrate",
      "psql",
      "build",
      "alarms",
      "launchctl",
      "git.fetch",
      "git.reset",
    ],
    fn(key) { support.plant(scene:, key:, answer: support.quiet) },
  )
  support.plant(
    scene:,
    key: support.connections,
    answer: Answer(exits: [1], output: "", error: ""),
  )
  body(scene)
}

/// The text of env.sh: the source database and the character the bots stand near, each when asked.
pub fn env_text(source source: Bool, near near: Bool) -> String {
  string.concat([
    case source {
      True -> "export GENESIS_SOAK_SOURCE_DATABASE=" <> source_database <> "\n"
      False -> ""
    },
    case near {
      True -> "export GENESIS_SOAK_NEAR='Soak Near'\n"
      False -> ""
    },
  ])
}

/// Writes env.sh of the scene's home.
pub fn plant_env(scene scene: Scene, text text: String) -> Nil {
  support.plant_home_file(scene:, name: "env.sh", text:)
}

/// The soak's own folder under the home.
pub fn soak_folder(scene: Scene) -> String {
  scene.home <> "/soak"
}

/// The run's folder (the id `run_id` names).
pub fn run_folder(scene: Scene) -> String {
  soak_folder(scene) <> "/runs/" <> run_id
}

/// The launcher's lock folder.
pub fn lock_folder(scene: Scene) -> String {
  soak_folder(scene) <> "/run.lock"
}

/// The text of a file under the run's folder; empty when there is none.
pub fn run_file(scene scene: Scene, name name: String) -> String {
  result.unwrap(simplifile.read(run_folder(scene) <> "/" <> name), "")
}

/// The launcher's log; empty when it wrote none.
pub fn log_of(scene: Scene) -> String {
  result.unwrap(simplifile.read(scene.home <> "/soak.log"), "")
}

/// The variables every row runs the launcher with: one bot that runs its 0 minutes (so it is not
/// early when it ends) unless the row says otherwise, a poll that is short, and the wait for the ready line.
fn base() -> List(#(String, String)) {
  [
    #("GENESIS_SOAK_RUN_ID", run_id),
    #("GENESIS_SOAK_BOT_COUNT", "1"),
    #("GENESIS_SOAK_BOT_MINUTES", "0"),
    #("GENESIS_SOAK_POLL_SECONDS", "0.05"),
    #("GENESIS_SOAK_ALARM_EVERY_SECONDS", "1"),
    #("GENESIS_SOAK_EARLY_RESTART_SECONDS", "1"),
    #("GENESIS_SOAK_READY_SECONDS", "20"),
    #("GENESIS_SOAK_KILL_GRACE_SECONDS", "5"),
  ]
}

/// Runs the launcher to its end, with the base variables and these extra ones, which come last so
/// that a variable a row sets replaces the base's (`env` keeps the last of two of the same name).
pub fn run(scene scene: Scene, extra extra: List(#(String, String))) -> Ran {
  support.run_script(
    scene:,
    script: launcher,
    extra: list.append(base(), extra),
  )
}

/// Plants a server that prints its ready line and goes on running until the launcher ends it.
pub fn plant_serving_server(scene scene: Scene) -> Nil {
  support.plant(
    scene:,
    key: "server",
    answer: Answer(exits: [0], output: ready_line, error: ""),
  )
  let assert Ok(Nil) =
    simplifile.write(scene.fakes <> "/answers/server.hold", "")
  Nil
}

/// Plants the sitting bot's two runs for the bot `number`: `--prepare` prints the line the
/// launcher reads the bot's login from, and `--prepared` ends at once with this status, or
/// goes on running when `hold`.
pub fn plant_bot(
  scene scene: Scene,
  number number: Int,
  hold hold: Bool,
  status status: Int,
) -> Nil {
  let bot = int.to_string(number)
  support.plant(
    scene:,
    key: "prepare." <> bot,
    answer: Answer(
      exits: [0],
      output: "prepared: list soak-bot-"
        <> bot
        <> " in GENESIS_RECORD_ACCOUNTS, start the sitting, then run the bot with --prepared\n",
      error: "",
    ),
  )
  support.plant(
    scene:,
    key: "bot." <> bot,
    answer: Answer(exits: [status], output: "", error: ""),
  )
  case hold {
    True -> {
      let assert Ok(Nil) =
        simplifile.write(scene.fakes <> "/answers/bot." <> bot <> ".hold", "")
      Nil
    }
    False -> Nil
  }
}

/// Runs the launcher with this many bots, every one of which is prepared and started and goes on
/// running, then ends it with the live lock. The `--as` values it gave are then in `bot_names`.
pub fn run_bots(scene scene: Scene, count count: Int) -> Ran {
  plant_serving_server(scene:)
  let numbers = number_support.counting(from: 1, count:)
  list.each(numbers, fn(number) {
    plant_bot(scene:, number:, hold: True, status: 0)
  })
  run_until_stopped(
    scene:,
    extra: [#("GENESIS_SOAK_BOT_COUNT", int.to_string(count))],
    condition: fn() {
      processes_started(scene:, keys: [
        "server",
        ..list.map(numbers, fn(number) { "bot." <> int.to_string(number) })
      ])
    },
  )
}

/// The `--as` values of the calls of the bot `number`'s `kind` (`prepare` or `bot`, the fake's key),
/// in the order they were made.
pub fn bot_names(
  scene scene: Scene,
  kind kind: String,
  number number: Int,
) -> List(String) {
  result.unwrap(
    simplifile.read(
      scene.fakes <> "/as." <> kind <> "." <> int.to_string(number),
    ),
    "",
  )
  |> string.split("\n")
  |> list.filter(fn(name) { name != "" })
}

/// Runs the launcher in a process of its own and waits until `condition` holds or the launcher
/// has ended, then does `then` (the row's stop: the live lock, or the end of the server) and
/// waits for the launcher to end. A launcher that ended before the state the row waits for
/// fails the row with its output, so a regression does not hang the test. The launcher's output
/// and status are the run's.
pub fn run_until(
  scene scene: Scene,
  extra extra: List(#(String, String)),
  condition condition: fn() -> Bool,
  then then: fn() -> Nil,
) -> Ran {
  let ended = scene.folder <> "/ended"
  process.spawn_unlinked(fn() {
    let Ran(output:, status:) = run(scene:, extra:)
    let assert Ok(Nil) = simplifile.write(ended <> ".out", output)
    let assert Ok(Nil) = simplifile.write(ended, int.to_string(status))
    Nil
  })
  event_wait.until("the launcher's state the row waits for, or its end", fn() {
    condition() || has_ended(scene.folder)
  })
  case condition() {
    True -> then()
    False -> {
      let output = result.unwrap(simplifile.read(ended <> ".out"), "")
      panic as {
        "the launcher ended before the state the row waits for; it printed "
        <> output
      }
    }
  }
  event_wait.until("the launcher to end", fn() { has_ended(scene.folder) })
  let assert Ok(output) = simplifile.read(ended <> ".out")
  let assert Ok(status) = ended_status(scene.folder)
  Ran(output:, status:)
}

/// The status the launcher ended with, read from the `ended` file `run_until` has its process
/// write in the run's folder; `Error` while the file is missing or holds no whole number.
pub fn ended_status(folder: String) -> Result(Int, Nil) {
  simplifile.read(folder <> "/ended")
  |> result.replace_error(Nil)
  |> result.try(int.parse)
}

/// Whether the launcher's process has ended: its `ended` file holds a status. The process
/// creates the file and only then writes the status (`simplifile.write`), so a file that
/// exists is not yet the end; a reader that took it so read an empty status.
pub fn has_ended(folder: String) -> Bool {
  result.is_ok(ended_status(folder))
}

/// Runs the launcher as `run_until` does and ends it with the live lock (it stops its bots
/// and server for it).
pub fn run_until_stopped(
  scene scene: Scene,
  extra extra: List(#(String, String)),
  condition condition: fn() -> Bool,
) -> Ran {
  run_until(scene:, extra:, condition:, then: fn() {
    support.plant_live_lock(scene:, record: None)
  })
}

/// Ends the process with this id as its owner's `kill` would (SIGTERM), so the launcher that
/// started it takes its status.
pub fn end_process(pid: Int) -> Nil {
  let assert Ok(_) =
    shellout.command(
      run: "kill",
      with: ["-TERM", int.to_string(pid)],
      in: ".",
      opt: [],
    )
  Nil
}

/// Whether each of these fakes (keys of `plant_serving_server` and `plant_bot`) has started and
/// recorded its process id: a row that expects the launcher to end a process waits for this
/// first, so the process it ends is one that exists.
pub fn processes_started(scene scene: Scene, keys keys: List(String)) -> Bool {
  list.all(keys, fn(key) { support.blocked_pids(scene:, key:) != [] })
}

/// The number of calls so far with these words.
pub fn call_count(scene scene: Scene, words words: String) -> Int {
  list.count(support.calls(scene), string.contains(_, words))
}

/// Makes the file or folder at `path` this many hours old.
pub fn make_hours_old(path path: String, hours hours: Int) -> Nil {
  let assert Ok(_) =
    shellout.command(
      run: "touch",
      with: ["-t", hours_ago_stamp(hours), path],
      in: ".",
      opt: [],
    )
  Nil
}

@external(erlang, "soak_support_ffi", "hours_ago_stamp")
fn hours_ago_stamp(hours: Int) -> String

/// The scene's user home, where the launchd agent's plist goes.
pub fn user_home(scene: Scene) -> String {
  scene.folder <> "/user"
}
