//// `scripts/workflow/play_service/coverage.sh`, which gives the key of the
//// checkout it is in (`key`) and runs the coverage tool for the dashboard
//// (`run`), under `/bin/bash` (3.2 on a Mac, which the host runs).
////
//// Each test plants a git repository in the scene's folder that holds copies
//// of `coverage.sh` and `lib.sh` at their own relative paths, because the
//// script finds its checkout from its own place, as `control.sh` does. A
//// stand-in `gleam` stands first on the scene's `PATH` and records every call
//// to `$FAKE_DIR/calls` (`support.calls`), so the tool is never run. A `run`
//// that reads a result is started as the dashboard's runner starts a script (the real
//// `script.run_with`, whose port gives the script an open standard input); the
//// three that signal or kill the script or close its input start it in a shell that
//// holds a fifo for its input. No value of the real `env.sh` is read: the
//// password is planted in the scene's own `env.sh`.

import genesis_prime/data/ascii
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import scripts/workflow/play_service/play_service_support.{type Ran, type Scene} as support
import shellout
import simplifile
import tools/dashboard/script
import tools/owned_test
import unitest

const script_folder = "scripts/workflow/play_service"

/// The password a test plants in the scene's `env.sh`.
const password = "planted-coverage-password-5f3a"

/// A `gleam` that prints on both streams, records where it was called and with
/// what, and ends with the status the test planted in `gleam.status`.
const reporting_tool =
  "#!/bin/bash
echo \"gleam $*\" >> \"$FAKE_DIR/calls\"
pwd -P >> \"$FAKE_DIR/gleam.dirs\"
echo \"the tool's report\"
echo \"the tool's complaint\" >&2
exit \"$(cat \"$FAKE_DIR/gleam.status\")\"
"

/// A `gleam` that records the five database variables it was given, and
/// prints a line of its own that holds none of them.
const recording_tool =
  "#!/bin/bash
echo \"gleam $*\" >> \"$FAKE_DIR/calls\"
for name in PGHOST PGPORT PGUSER PGDATABASE PGPASSWORD; do
  echo \"$name=${!name}\"
done > \"$FAKE_DIR/gleam.env\"
echo \"the tool's report\"
"

/// A `gleam` that never ends by itself: it starts a child that prints every
/// second and a `sleep`, records the process ids of the three and waits.
const waiting_tool =
  "#!/bin/bash
echo \"gleam $*\" >> \"$FAKE_DIR/calls\"
( while :; do echo tick; sleep 1; done ) &
printer=$!
sleep 300 &
sleeper=$!
echo \"$$ $printer $sleeper\" > \"$FAKE_DIR/gleam.pids\"
wait
"

fn coverage_path(checkout checkout: String) -> String {
  checkout <> "/" <> script_folder <> "/coverage.sh"
}

/// Plants the checkout the script is run from: copies of `coverage.sh` and
/// `lib.sh` at their own relative paths and a file `tracked.txt`, all committed
/// when `repository` is True. Gives its path.
fn plant_checkout(scene scene: Scene, repository repository: Bool) -> String {
  let checkout = scene.folder <> "/checkout"
  list.each(["coverage.sh", "lib.sh"], fn(name) {
    let assert Ok(text) = simplifile.read(script_folder <> "/" <> name)
      as { "the repository holds " <> name }
    support.write_executable(
      checkout <> "/" <> script_folder <> "/" <> name,
      text,
    )
  })
  let assert Ok(Nil) = simplifile.write(checkout <> "/tracked.txt", "one\n")
  case repository {
    True -> {
      let committed =
        support.run_shell(
          scene:,
          commands: "cd '"
            <> checkout
            <> "' && git init -q && git add -A && git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m planted",
          extra: [],
        )
      assert committed.status == 0 as committed.output
    }
    False -> Nil
  }
  checkout
}

/// The commit the planted checkout stands on.
fn head_of(scene scene: Scene, checkout checkout: String) -> String {
  let ran =
    support.run_shell(
      scene:,
      commands: "git -C '" <> checkout <> "' rev-parse HEAD",
      extra: [],
    )
  assert ran.status == 0 as ran.output
  string.trim(ran.output)
}

fn run_key(scene scene: Scene, checkout checkout: String) -> Ran {
  support.run_script_with(
    scene:,
    script: coverage_path(checkout:),
    arguments: ["key"],
    extra: [],
  )
}

/// The text of the one line `commit=COMMIT changes=...` that `ran` printed,
/// after `changes=`.
fn changes_of(ran ran: Ran, commit commit: String) -> String {
  let assert Ok(#("", rest)) =
    string.split_once(ran.output, "commit=" <> commit <> " changes=")
    as { "not the key line of the commit: " <> ran.output }
  let assert Ok(#(changes, "")) = string.split_once(rest, "\n")
    as { "not one line: " <> ran.output }
  changes
}

/// Whether `text` reads as a hash: at least twelve lower-case hexadecimal
/// digits.
fn is_hash(text text: String) -> Bool {
  string.length(text) >= 12
  && list.all(string.to_graphemes(text), ascii.is_lowercase_hex_digit)
}

/// Writes the content of the planted checkout's tracked file.
fn edit_tracked(checkout checkout: String, text text: String) -> Nil {
  let assert Ok(Nil) = simplifile.write(checkout <> "/tracked.txt", text)
  Nil
}

/// Plants the scene's `env.sh` with these lines.
fn plant_env_sh(scene scene: Scene, lines lines: List(String)) -> Nil {
  support.plant_home_file(scene:, name: "env.sh", text: support.file_of(lines))
}

/// Plants an `env.sh` that holds the planted password.
fn plant_password(scene scene: Scene) -> Nil {
  plant_env_sh(scene:, lines: ["GENESIS_PLAY_PGPASSWORD=" <> password])
}

/// Plants the stand-in `gleam`.
fn plant_tool(scene scene: Scene, text text: String) -> Nil {
  support.write_executable(scene.fakes <> "/gleam", text)
}

/// The folder as `pwd -P` prints it, with its symbolic links resolved.
fn physical(path path: String) -> String {
  let assert Ok(output) =
    shellout.command(
      run: "/bin/sh",
      with: ["-c", "cd \"$1\" && pwd -P", "sh", path],
      in: ".",
      opt: [],
    )
    as { "the folder is there: " <> path }
  string.trim(output)
}

/// Runs `coverage.sh run` as the dashboard's runner starts a script: through
/// the real `script.run_with`, in the scene's environment, and gives what it
/// printed and its status.
fn run_as_the_dashboard_does(
  scene scene: Scene,
  checkout checkout: String,
) -> #(String, Int) {
  let wrapper = scene.folder <> "/run-coverage"
  support.write_executable(
    wrapper,
    string.trim_end(support.wrapper(scene:, script: coverage_path(checkout:)))
      <> " run\n",
  )
  let assert Ok(finished) =
    script.run_with(
      path: wrapper,
      arguments: [],
      environment: [],
      deadline_ms: 120_000,
    )
    as "the script ended before its deadline"
  let assert Ok(text) = bit_array.to_string(finished.output)
    as "the script's output is UTF-8"
  #(text, finished.status)
}

/// Runs `coverage.sh run` with the waiting tool in the background of a shell
/// that holds the script's standard input (a fifo) open, waits until the tool
/// has recorded its process ids (thirty seconds at most), then runs `ending` in
/// that shell and waits for the script to end (thirty seconds at most: a script
/// that never ends fails the test, it does not hang it). Gives the process ids
/// of the tool, its child and its `sleep` that were still alive when the script
/// ended; any it finds it ends, so a failure leaves none behind. With `settling`
/// False they must be gone when the script is: the script ends them itself. With
/// it True the shell waits for them (ten seconds at most) after the script has
/// ended, for an ending that kills the script, whose group is then ended by the
/// watcher it started, and that acts after the script is gone.
fn survivors_after(
  scene scene: Scene,
  checkout checkout: String,
  ending ending: String,
  settling settling: Bool,
) -> List(Int) {
  plant_password(scene:)
  plant_tool(scene:, text: waiting_tool)
  let commands =
    string.join(
      [
        "fifo=\"$FAKE_DIR/in\"",
        "mkfifo \"$fifo\"",
        "/bin/bash '"
          <> coverage_path(checkout:)
          <> "' run < \"$fifo\" > \"$FAKE_DIR/script.out\" 2>&1 &",
        "script=$!",
        "exec 9> \"$fifo\"",
        "waited=0",
        "until [ -s \"$FAKE_DIR/gleam.pids\" ] || ! kill -0 \"$script\" 2>/dev/null || [ \"$waited\" -ge 300 ]; do sleep 0.1; waited=$((waited + 1)); done",
        ending,
        "waited=0",
        "while kill -0 \"$script\" 2>/dev/null && [ \"$waited\" -lt 300 ]; do sleep 0.1; waited=$((waited + 1)); done",
        "if kill -0 \"$script\" 2>/dev/null; then echo \"script did not end in 30 s\"; kill -KILL \"$script\"; fi",
        "wait \"$script\"",
        "echo \"script ended with status $?\"",
        case settling {
          True ->
            "for pid in $(cat \"$FAKE_DIR/gleam.pids\"); do waited=0; while kill -0 \"$pid\" 2>/dev/null && [ \"$waited\" -lt 100 ]; do sleep 0.1; waited=$((waited + 1)); done; done"
          False -> ":"
        },
      ],
      "\n",
    )
  let ran = support.run_shell(scene:, commands:, extra: [])
  let printed = result.unwrap(simplifile.read(scene.fakes <> "/script.out"), "")
  let assert Ok(recorded) = simplifile.read(scene.fakes <> "/gleam.pids")
    as {
      "the tool was never started; the script printed: "
      <> printed
      <> "; the shell printed: "
      <> ran.output
    }
  let pids =
    string.split(string.trim(recorded), " ")
    |> list.map(fn(word) {
      let assert Ok(pid) = int.parse(word)
        as { "not a process id: " <> recorded }
      pid
    })
  assert list.length(pids) == 3 as recorded
  let alive = list.filter(pids, fn(pid) { support.alive(pid:) })
  list.each(alive, fn(pid) { support.end_process(pid:) })
  assert string.contains(ran.output, "script ended with status") as ran.output
  assert !string.contains(ran.output, "did not end") as ran.output
  alive
}

pub fn coverage_sh_key_prints_the_commit_and_changes_none_for_a_clean_checkout_and_a_hash_that_follows_the_tracked_changes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  let checkout = plant_checkout(scene:, repository: True)
  let commit = head_of(scene:, checkout:)
  assert string.length(commit) == 40

  // A clean checkout: the commit and no changes.
  let clean = run_key(scene:, checkout:)
  assert clean.status == 0 as clean.output
  assert clean.output == "commit=" <> commit <> " changes=none\n"

  // An untracked file is in no hash: the key does not follow it.
  let assert Ok(Nil) = simplifile.write(checkout <> "/untracked.txt", "new\n")
  assert run_key(scene:, checkout:) == clean

  // A tracked file edited: a hash; the same hash on a second run; a different
  // hash for a different edit.
  edit_tracked(checkout:, text: "two\n")
  let first = changes_of(run_key(scene:, checkout:), commit)
  assert is_hash(first) as first
  assert changes_of(run_key(scene:, checkout:), commit) == first
  edit_tracked(checkout:, text: "three\n")
  let second = changes_of(run_key(scene:, checkout:), commit)
  assert is_hash(second) as second
  assert second != first

  // The edit undone: the checkout is clean again.
  edit_tracked(checkout:, text: "one\n")
  assert run_key(scene:, checkout:) == clean
}

pub fn coverage_sh_key_exits_non_zero_with_a_reason_in_words_when_its_folder_is_not_a_git_checkout_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  let checkout = plant_checkout(scene:, repository: False)

  // No folder above the scene's is searched for a repository.
  let ran =
    support.run_script_with(
      scene:,
      script: coverage_path(checkout:),
      arguments: ["key"],
      extra: [#("GIT_CEILING_DIRECTORIES", physical(path: scene.folder))],
    )

  assert ran.status != 0 as ran.output
  assert string.contains(ran.output, "is not a git checkout") as ran.output
  assert !string.contains(ran.output, "commit=") as ran.output
}

pub fn coverage_sh_run_prints_what_the_tool_prints_standard_error_included_and_ends_with_the_tools_status_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  let checkout = plant_checkout(scene:, repository: True)
  plant_password(scene:)
  plant_tool(scene:, text: reporting_tool)

  // The tool ends well, on a breach (1) and on any other status (2): the
  // script's output is the tool's, both streams in the order written, and its
  // status is the tool's.
  list.each([0, 1, 2], fn(status) {
    let assert Ok(Nil) =
      simplifile.write(scene.fakes <> "/gleam.status", int.to_string(status))
    let #(text, ended) = run_as_the_dashboard_does(scene:, checkout:)
    assert ended == status
    assert text == "the tool's report\nthe tool's complaint\n"
  })

  // Each run called `gleam run -m tools/coverage` in the checkout.
  assert support.calls(scene) == list.repeat("gleam run -m tools/coverage", 3)
  assert support.lines_of(scene, "gleam.dirs")
    == list.repeat(physical(path: checkout), 3)
}

pub fn coverage_sh_run_sets_the_five_database_variables_from_env_sh_and_prints_none_of_the_values_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  let checkout = plant_checkout(scene:, repository: True)
  plant_tool(scene:, text: recording_tool)
  let given = fn(port) {
    "PGHOST=127.0.0.1\nPGPORT="
    <> port
    <> "\nPGUSER=postgres\nPGDATABASE=genesis_play\nPGPASSWORD="
    <> password
    <> "\n"
  }

  // The play database's own address and names, and the password of `env.sh`.
  plant_password(scene:)
  let #(text, ended) = run_as_the_dashboard_does(scene:, checkout:)
  assert ended == 0 as text
  assert text == "the tool's report\n"
  assert simplifile.read(scene.fakes <> "/gleam.env") == Ok(given("5434"))

  // `env.sh` may move the port (`GENESIS_PLAY_PGPORT`, as `session.sh` reads
  // it); the password is printed nowhere.
  plant_env_sh(scene:, lines: [
    "GENESIS_PLAY_PGPASSWORD=" <> password,
    "GENESIS_PLAY_PGPORT=5999",
  ])
  let #(moved_text, moved_ended) = run_as_the_dashboard_does(scene:, checkout:)
  assert moved_ended == 0 as moved_text
  assert simplifile.read(scene.fakes <> "/gleam.env") == Ok(given("5999"))
  assert !string.contains(text, password)
  assert !string.contains(moved_text, password)
}

pub fn coverage_sh_run_refuses_with_a_reason_naming_env_sh_when_the_password_is_missing_and_starts_no_tool_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  let checkout = plant_checkout(scene:, repository: True)
  plant_tool(scene:, text: reporting_tool)
  let refused = fn() {
    let #(text, ended) = run_as_the_dashboard_does(scene:, checkout:)
    assert ended == 1 as text
    assert string.contains(text, "env.sh") as text
  }

  // No `env.sh`, and the same refusal again: a page reads the reason on every
  // run, so a repeated reason is printed again.
  refused()
  refused()

  // An `env.sh` whose password is empty.
  plant_env_sh(scene:, lines: ["GENESIS_PLAY_PGPASSWORD="])
  refused()

  assert support.calls(scene) == []
}

pub fn coverage_sh_run_ends_the_tool_and_everything_the_tool_started_when_the_script_is_signalled_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  let checkout = plant_checkout(scene:, repository: True)

  // The shell holds the script's input open and sends TERM to the script only.
  assert survivors_after(
      scene:,
      checkout:,
      ending: "kill -TERM \"$script\"",
      settling: False,
    )
    == []
}

pub fn coverage_sh_run_ends_the_tool_when_its_standard_input_closes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  let checkout = plant_checkout(scene:, repository: True)

  // The shell closes the script's input and signals nothing: the owner's death
  // closes a port's pipes the same way. The tool never ends by itself, so the
  // script ends only by ending it.
  assert survivors_after(
      scene:,
      checkout:,
      ending: "exec 9>&-",
      settling: False,
    )
    == []
}

pub fn coverage_sh_run_ends_the_tool_and_everything_the_tool_started_through_its_watcher_when_the_script_is_killed_and_its_standard_input_closes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  let checkout = plant_checkout(scene:, repository: True)

  // KILL gives the script no chance to clean up: the end of the tool is the
  // watcher's, when the shell then closes the script's input. The dashboard's
  // runner reaches this when the script's own cleanup outlasts its wait.
  assert survivors_after(
      scene:,
      checkout:,
      ending: "kill -KILL \"$script\"; exec 9>&-",
      settling: True,
    )
    == []
}
