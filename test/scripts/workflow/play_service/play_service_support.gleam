//// Scenes for the tests of the play service's shell scripts (`scripts/workflow/play_service`):
//// a folder of its own holding a planted `GENESIS_HOME` and a folder of fake
//// `podman`, `lsof` and `gh` (`play_service_fake_tool.sh`), and a run of a script or
//// of a `lib.sh` function through `/usr/bin/env -i` with a `PATH` of the fakes
//// then `/usr/bin:/bin` only. The real `podman` and `lsof` are not on that
//// path, so a call a test did not plan fails closed and CI needs no Podman.
////
//// `state.sh` waits for a bounded call by looks; each run's `look` is the fake
//// `play_service_fake_look.sh`, so a call that answers never outlasts its bound
//// and a blocked call is ended after its counted looks, whatever the load.
////
//// Real `ps`, `sed`, `find`, `kill` and `touch` run: a lock owner is a real
//// process, and its `started` text is read by `ps`.

import envoy
import filepath
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import shellout
import simplifile
import support/planted_table

/// A test's own folder: `home` is the planted `GENESIS_HOME`, `fakes` holds the
/// fake tools, their `answers` and their `calls` log.
pub type Scene {
  Scene(folder: String, home: String, fakes: String)
}

/// What a fake tool does on a call: the exit statuses in turn (the last one
/// stands for later calls), and what it prints.
pub type Answer {
  Answer(exits: List(Int), output: String, error: String)
}

/// One run of a script or function: everything it printed (standard error
/// included) and its exit status.
pub type Ran {
  Ran(output: String, status: Int)
}

/// An answer that exits 0 and prints nothing.
pub const quiet = Answer(exits: [0], output: "", error: "")

/// Runs the body with a scene of its own, removed afterwards.
pub fn with_scene(body body: fn(Scene) -> a) -> a {
  use folder <- planted_table.with_folder(result.unwrap(
    envoy.get("TMPDIR"),
    "/tmp",
  ))
  let scene = Scene(folder:, home: folder <> "/home", fakes: folder <> "/fakes")
  let assert Ok(Nil) = simplifile.create_directory_all(scene.home)
  let assert Ok(Nil) =
    simplifile.create_directory_all(scene.fakes <> "/answers")
  list.each(["podman", "lsof", "gh"], plant_tool(scene:, name: _))
  let assert Ok(look) =
    simplifile.read(
      "test/scripts/workflow/play_service/play_service_fake_look.sh",
    )
    as "the fake look's script is in the repository"
  let look_path = scene.fakes <> "/look"
  let assert Ok(Nil) = simplifile.write(look_path, look)
  let assert Ok(Nil) = simplifile.set_permissions_octal(look_path, 0o755)
  body(scene)
}

/// Puts the fake tool in the scene's folder of fakes under `name`, so a call of
/// `name` is recorded and answered from the planted files.
pub fn plant_tool(scene scene: Scene, name name: String) -> Nil {
  let assert Ok(tool) =
    simplifile.read(
      "test/scripts/workflow/play_service/play_service_fake_tool.sh",
    )
    as "the fake tool's script is in the repository"
  write_executable(scene.fakes <> "/" <> name, tool)
}

/// Plants what the fake tools answer to the call `key` names (see
/// `play_service_fake_tool.sh`).
pub fn plant(
  scene scene: Scene,
  key key: String,
  answer answer: Answer,
) -> Nil {
  let base = scene.fakes <> "/answers/" <> key
  let exits = list.map(answer.exits, int.to_string)
  let assert Ok(Nil) =
    simplifile.write(base <> ".exit", string.join(exits, "\n") <> "\n")
  let assert Ok(Nil) = simplifile.write(base <> ".out", answer.output)
  let assert Ok(Nil) = simplifile.write(base <> ".err", answer.error)
  Nil
}

/// Makes the call `key` names wait until its caller ends it, and record its
/// process id.
pub fn plant_block(scene scene: Scene, key key: String) -> Nil {
  let assert Ok(Nil) =
    simplifile.write(scene.fakes <> "/answers/" <> key <> ".block", "")
  Nil
}

/// The process ids the blocked call `key` recorded, one per call.
pub fn blocked_pids(scene scene: Scene, key key: String) -> List(Int) {
  result.unwrap(simplifile.read(blocked_pid_path(scene:, key:)), "")
  |> string.split("\n")
  |> list.filter_map(fn(line) { int.parse(string.trim(line)) })
}

/// The file whose presence holds every look of a bounded call; a test's shell
/// removes it to let the looks go on.
pub fn look_hold_path(scene scene: Scene) -> String {
  scene.fakes <> "/look.hold"
}

/// Holds every look of a bounded call until the file at `look_hold_path` is
/// removed; the first look records the process id of the shell that waits for
/// the call.
pub fn hold_looks(scene scene: Scene) -> Nil {
  let assert Ok(Nil) = simplifile.write(look_hold_path(scene:), "")
  Nil
}

/// The path of the file that holds the process id of the shell that waits for
/// a call whose looks are held.
pub fn look_waiter_path(scene: Scene) -> String {
  scene.fakes <> "/look.waiter"
}

/// The path of the file the blocked call `key` records its process id in.
pub fn blocked_pid_path(scene scene: Scene, key key: String) -> String {
  scene.fakes <> "/answers/" <> key <> ".pid"
}

/// The name of the server's container.
pub const server_container = "genesis-play"

/// The name of the play database's container.
pub const database_container = "genesis-play-postgres"

/// The key of `podman info`.
pub const info = "info"

/// The key of `podman container exists NAME`.
pub fn exists(name: String) -> String {
  "exists." <> name
}

/// The key of the status inspect of container `name`.
pub fn status(name: String) -> String {
  "status." <> name
}

/// The key of the labels inspect of container `name`.
pub fn labels(name: String) -> String {
  "labels." <> name
}

/// The key of the StartedAt inspect of container `name`.
pub fn started_at(name: String) -> String {
  "started." <> name
}

/// The key of `podman stop ... NAME`.
pub fn stop(name: String) -> String {
  "stop." <> name
}

/// The key of `podman start NAME`.
pub fn start(name: String) -> String {
  "start." <> name
}

/// The key of `podman exec ... pg_isready`.
pub const ready = "ready"

/// The key of `podman machine start`.
pub const machine_start = "machine.start"

/// The key of `lsof`.
pub const connections = "connections"

/// Plants a container that exists with this status.
pub fn plant_status(
  scene scene: Scene,
  name name: String,
  status word: String,
) -> Nil {
  plant(scene:, key: exists(name), answer: quiet)
  plant(
    scene:,
    key: status(name),
    answer: Answer(..quiet, output: word <> "\n"),
  )
}

/// Plants a container that exists with this status and these labels
/// (`REVISION ADDRESS RUNNING`, as `server_state` reads them).
pub fn plant_container(
  scene scene: Scene,
  name name: String,
  status word: String,
  labels line: String,
) -> Nil {
  plant_status(scene:, name:, status: word)
  plant(
    scene:,
    key: labels(name),
    answer: Answer(..quiet, output: line <> "\n"),
  )
}

/// Plants a Podman machine that answers, with the play network and a running
/// Postgres container that accepts connections.
pub fn plant_database_up(scene: Scene) -> Nil {
  list.each([info, "network.exists", ready], fn(key) {
    plant(scene:, key:, answer: quiet)
  })
  plant_status(scene:, name: database_container, status: "running")
  plant(
    scene:,
    key: "running." <> database_container,
    answer: Answer(..quiet, output: "true\n"),
  )
}

/// Every call the fake tools recorded, in order, as `TOOL ARGUMENTS`.
pub fn calls(scene: Scene) -> List(String) {
  lines_of(scene, "calls")
}

/// Every `gh` call the fake recorded, in order, as `TOKEN ARGUMENTS`: TOKEN is the
/// GH_TOKEN the call was given, `unset` when it had none.
pub fn gh_tokens(scene: Scene) -> List(String) {
  lines_of(scene, "gh.tokens")
}

/// The shell the scripts run in: `/bin/bash` (3.2 on a Mac, which launchd
/// runs) where it exists.
fn bash() -> String {
  case simplifile.is_file("/bin/bash") {
    Ok(True) -> "/bin/bash"
    _ -> "bash"
  }
}

fn environment(
  scene scene: Scene,
  extra extra: List(#(String, String)),
) -> List(String) {
  list.flatten([
    [
      "-i",
      "PATH=" <> scene.fakes <> ":/usr/bin:/bin",
      "GENESIS_HOME=" <> scene.home,
      "FAKE_DIR=" <> scene.fakes,
      "TMPDIR=" <> scene.folder,
      "GENESIS_PLAY_LOOK_COMMAND=" <> scene.fakes <> "/look",
    ],
    list.map(extra, fn(pair) { pair.0 <> "=" <> pair.1 }),
  ])
}

fn ran(result: Result(String, #(Int, String))) -> Ran {
  case result {
    Ok(output) -> Ran(output:, status: 0)
    Error(#(status, output)) -> Ran(output:, status:)
  }
}

/// Runs the repository's script `path` with the scene's environment and these
/// extra variables.
pub fn run_script(
  scene scene: Scene,
  script path: String,
  extra extra: List(#(String, String)),
) -> Ran {
  run_script_with(scene:, script: path, arguments: [], extra:)
}

/// Runs the repository's script `path` as `run_script` does, with these
/// command-line arguments.
pub fn run_script_with(
  scene scene: Scene,
  script path: String,
  arguments arguments: List(String),
  extra extra: List(#(String, String)),
) -> Ran {
  ran(
    shellout.command(
      run: "/usr/bin/env",
      with: list.flatten([
        environment(scene:, extra:),
        [bash(), path],
        arguments,
      ]),
      in: ".",
      opt: [],
    ),
  )
}

const state_script = "scripts/workflow/play_service/state.sh"

/// Runs `state.sh` with the scene's environment and these extra variables.
pub fn run_state(scene: Scene, extra: List(#(String, String))) -> Ran {
  run_script(scene:, script: state_script, extra:)
}

/// The base of the rows about files: the machine is down, so no container is asked.
pub fn machine_down(scene: Scene) -> Nil {
  plant(scene:, key: info, answer: Answer(..quiet, exits: [125]))
}

/// The text of an executable file that runs the repository's script `path` as
/// `run_script` does, for a caller that starts the script itself (the
/// dashboard's runner); the scene's environment stands in place of the caller's.
pub fn wrapper(scene scene: Scene, script path: String) -> String {
  let words =
    list.append(environment(scene:, extra: []), [bash(), path])
    |> list.map(fn(word) { "'" <> string.replace(word, "'", "'\\''") <> "'" })
  "#!/bin/bash\nexec /usr/bin/env " <> string.join(words, " ") <> "\n"
}

/// The key of `podman container inspect --format {{.Id}} NAME`.
pub fn identity(name: String) -> String {
  "identity." <> name
}

/// The key of `podman logs ... NAME`.
pub fn container_log(name: String) -> String {
  "logs." <> name
}

/// Plants the id that `podman container inspect --format {{.Id}} NAME` prints.
pub fn plant_identity(
  scene scene: Scene,
  name name: String,
  id id: String,
) -> Nil {
  plant(
    scene:,
    key: identity(name),
    answer: Answer(exits: [0], output: id <> "\n", error: ""),
  )
}

/// Plants what `podman logs ... NAME` prints, whatever it is asked.
pub fn plant_container_log(
  scene scene: Scene,
  name name: String,
  text text: String,
) -> Nil {
  plant(
    scene:,
    key: container_log(name),
    answer: Answer(exits: [0], output: text, error: ""),
  )
}

/// Plants a Podman that cannot be reached: every call of the container `name`
/// fails with exit 125 and the words the measured Podman prints for a socket
/// that is not there.
pub fn plant_unreachable(scene scene: Scene, name name: String) -> Nil {
  let words =
    "Cannot connect to Podman. Please verify your connection to the Linux system using `podman system connection list`, or try `podman machine init` and `podman machine start` to manage a new Linux VM\nError: unable to connect to Podman socket: Get \"http://d/v6.1.4/libpod/_ping\": dial unix /nonexistent.sock: connect: no such file or directory\n"
  list.each([identity(name), container_log(name)], fn(key) {
    plant(scene:, key:, answer: Answer(exits: [125], output: "", error: words))
  })
}

/// Writes an executable that runs the scene's fake `podman` with the scene's
/// folder of fakes as its `FAKE_DIR`, for a caller that starts `podman` itself
/// as a program (the dashboard's container reader), and gives its path. The
/// fake takes the place of the program: one process, so the process id it
/// records is the one the caller ends.
pub fn plant_podman(scene scene: Scene) -> String {
  let path = scene.fakes <> "/podman-run"
  let assert Ok(Nil) =
    simplifile.write(
      path,
      "#!/bin/bash\nexec /usr/bin/env -i PATH=/usr/bin:/bin 'FAKE_DIR="
        <> string.replace(scene.fakes, "'", "'\\''")
        <> "' '"
        <> string.replace(scene.fakes <> "/podman", "'", "'\\''")
        <> "' \"$@\"\n",
    )
  let assert Ok(Nil) = simplifile.set_permissions_octal(path, 0o755)
  path
}

/// Runs `commands` in a shell that has sourced `lib.sh`, so a function of it is
/// called as the scripts call it. The run ends by printing `returned N` with
/// the last command's exit status.
pub fn run_library(
  scene scene: Scene,
  commands commands: String,
  extra extra: List(#(String, String)),
) -> Ran {
  run_shell(
    scene:,
    commands: ". scripts/workflow/play_service/lib.sh; "
      <> commands
      <> "; echo \"returned $?\"",
    extra:,
  )
}

/// Runs `commands` in a shell with the scene's environment.
pub fn run_shell(
  scene scene: Scene,
  commands commands: String,
  extra extra: List(#(String, String)),
) -> Ran {
  ran(
    shellout.command(
      run: "/usr/bin/env",
      with: list.append(environment(scene:, extra:), [bash(), "-c", commands]),
      in: ".",
      opt: [],
    ),
  )
}

/// The `key=value` lines of a report, by key; a line with no `=` is left out.
pub fn report(ran ran: Ran) -> Dict(String, String) {
  ran.output
  |> string.split("\n")
  |> list.filter_map(string.split_once(_, "="))
  |> dict.from_list
}

/// The operating-system process id of the test's own VM: a live lock owner.
@external(erlang, "play_service_support_ffi", "os_pid")
pub fn os_pid() -> Int

/// The process id that is the parent of every script the tests run: the VM starts a command
/// through a helper process of its own, so it is not `os_pid`. A shell started the same way
/// reports it.
pub fn caller_pid() -> Int {
  let assert Ok(output) =
    shellout.command(
      run: "/bin/sh",
      with: ["-c", "echo $PPID"],
      in: ".",
      opt: [],
    )
    as "the shell ran"
  let assert Ok(pid) = int.parse(string.trim(output))
  pid
}

/// The host's clock in whole seconds since 1970, as `date +%s` reads it.
@external(erlang, "play_service_support_ffi", "epoch_seconds")
pub fn epoch_seconds() -> Int

/// The process id of a process that has ended: no process holds it now.
pub fn ended_pid() -> Int {
  let assert Ok(output) =
    shellout.command(run: "/bin/sh", with: ["-c", "echo $$"], in: ".", opt: [])
    as "the shell ran"
  let assert Ok(pid) = int.parse(string.trim(output))
  pid
}

/// Whether a process with this id exists.
pub fn alive(pid pid: Int) -> Bool {
  result.is_ok(
    shellout.command(
      run: "kill",
      with: ["-0", int.to_string(pid)],
      in: ".",
      opt: [],
    ),
  )
}

/// Ends the process with this id at once, as a test's own cleanup does; a
/// process that is already gone is no error, so nothing is reported.
pub fn end_process(pid pid: Int) -> Nil {
  shellout.command(
    run: "kill",
    with: ["-KILL", int.to_string(pid)],
    in: ".",
    opt: [],
  )
  |> result.replace(Nil)
  |> result.unwrap(Nil)
}

/// The text `ps` gives for when process `pid` started, as the lock's owner
/// record keeps it (blanks collapsed); empty when no such process exists.
pub fn started_text(pid pid: Int) -> String {
  let text =
    shellout.command(
      run: "ps",
      with: ["-o", "lstart=", "-p", int.to_string(pid)],
      in: ".",
      opt: [],
    )
    |> result.unwrap("")
  text
  |> string.split(" ")
  |> list.map(string.trim)
  |> list.filter(fn(word) { word != "" })
  |> string.join(" ")
}

/// Makes the file or folder at `path` over a minute old.
pub fn make_old(path path: String) -> Nil {
  let assert Ok(_) =
    shellout.command(
      run: "touch",
      with: ["-t", "200001010000", path],
      in: ".",
      opt: [],
    )
  Nil
}

/// Makes the file or folder at `path` newer than any minute the test can take:
/// its time is far ahead, so it is under a minute old whatever the load.
pub fn make_young(path path: String) -> Nil {
  let assert Ok(_) =
    shellout.command(
      run: "touch",
      with: ["-t", "209901010000", path],
      in: ".",
      opt: [],
    )
  Nil
}

/// An owner record as `live_lock.sh` writes it: one `key=value` line per field.
pub fn owner_record(
  kind kind: String,
  folder folder: String,
  pid pid: Int,
  started started: String,
) -> String {
  "token=planted\nkind="
  <> kind
  <> "\nfolder="
  <> folder
  <> "\npid="
  <> int.to_string(pid)
  <> "\nstarted="
  <> started
  <> "\ncommit=planted\n"
}

/// The path of the live lock's folder.
pub fn live_lock_path(scene: Scene) -> String {
  scene.home <> "/live.lock"
}

/// The path of the update lock's folder.
pub fn update_lock_path(scene: Scene) -> String {
  scene.home <> "/play-service/update.lock"
}

/// Plants the live lock: its folder, and its owner record when there is one.
pub fn plant_live_lock(
  scene scene: Scene,
  record record: Option(String),
) -> Nil {
  plant_lock(live_lock_path(scene), record)
}

/// Plants the update lock: its folder, and its owner file (a process id) when
/// there is one.
pub fn plant_update_lock(scene scene: Scene, owner owner: Option(Int)) -> Nil {
  plant_lock(
    update_lock_path(scene),
    option.map(owner, fn(pid) { int.to_string(pid) <> "\n" }),
  )
}

fn plant_lock(folder: String, record: Option(String)) -> Nil {
  let assert Ok(Nil) = simplifile.create_directory_all(folder)
  case record {
    Some(text) -> {
      let assert Ok(Nil) = simplifile.write(folder <> "/owner", text)
      Nil
    }
    None -> Nil
  }
}

/// Writes `text` to the file `name` under the home, with its folders made.
pub fn plant_home_file(
  scene scene: Scene,
  name name: String,
  text text: String,
) -> Nil {
  let path = scene.home <> "/" <> name
  let assert Ok(Nil) =
    simplifile.create_directory_all(filepath.directory_name(path))
  let assert Ok(Nil) = simplifile.write(path, text)
  Nil
}

/// Plants the folder `name` under the home's `sittings`, with its `health.rec`
/// holding `health` when there is some.
pub fn plant_sitting(
  scene scene: Scene,
  name name: String,
  health health: Option(String),
) -> Nil {
  let assert Ok(Nil) =
    simplifile.create_directory_all(sitting_path(scene:, name:))
  case health {
    Some(text) ->
      plant_home_file(scene:, name: "sittings/" <> name <> "/health.rec", text:)
    None -> Nil
  }
}

/// The path of the sitting folder `name`.
pub fn sitting_path(scene scene: Scene, name name: String) -> String {
  scene.home <> "/sittings/" <> name
}

/// The path of the `health.rec` of the sitting folder `name`.
pub fn sitting_health_path(scene scene: Scene, name name: String) -> String {
  sitting_path(scene:, name:) <> "/health.rec"
}

/// The hold the way `stop.sh --hold` makes it.
pub fn plant_hold(scene: Scene) -> Nil {
  plant_home_file(scene:, name: "play-service/held", text: "")
}

/// Whether the hold file is there.
pub fn is_held(scene: Scene) -> Bool {
  simplifile.is_file(scene.home <> "/play-service/held") == Ok(True)
}

/// Every call the fake tools recorded, in order, with whether the hold file stood
/// when the call was made.
pub fn calls_with_hold(scene: Scene) -> List(#(String, Bool)) {
  calls_with_flag(scene, file: "holds", word: "held")
}

/// Every call the fake tools recorded, in order, with whether the updater's lock
/// folder stood when the call was made.
pub fn calls_with_update_lock(scene: Scene) -> List(#(String, Bool)) {
  calls_with_flag(scene, file: "locks", word: "locked")
}

fn calls_with_flag(
  scene: Scene,
  file file: String,
  word word: String,
) -> List(#(String, Bool)) {
  let flags = list.map(lines_of(scene, file), fn(line) { line == word })
  list.zip(calls(scene), flags)
}

/// Every call the fake tools recorded, in order, with the process id the updater's lock's
/// owner file held when the call was made (`none` when it held none).
pub fn calls_with_update_lock_owner(scene: Scene) -> List(#(String, String)) {
  list.zip(calls(scene), lines_of(scene, "owners"))
}

/// The lines of a file the fake tool writes one line to for each call, so line n answers
/// call n.
pub fn lines_of(scene: Scene, file: String) -> List(String) {
  result.unwrap(simplifile.read(scene.fakes <> "/" <> file), "")
  |> string.split("\n")
  |> list.filter(fn(line) { line != "" })
}

/// Plants a `mkdir` that writes the hold when it is asked to make the update lock's
/// folder, then makes it: a `stop.sh --hold` that ran after a check of the hold and
/// before the lock was taken.
pub fn plant_hold_when_the_lock_is_made(scene: Scene) -> Nil {
  write_executable(
    scene.fakes <> "/mkdir",
    "#!/bin/bash\ncase \"${*: -1}\" in\n  */update.lock)\n    /bin/mkdir -p \"$GENESIS_HOME/play-service\"\n    : >\"$GENESIS_HOME/play-service/held\"\n    ;;\nesac\nexec /bin/mkdir \"$@\"\n",
  )
}

/// Writes `text` to `path`, making its folder, as an executable.
pub fn write_executable(path: String, text: String) -> Nil {
  let assert Ok(Nil) =
    simplifile.create_directory_all(filepath.directory_name(path))
  let assert Ok(Nil) = simplifile.write(path, text)
  let assert Ok(Nil) = simplifile.set_permissions_octal(path, 0o755)
  Nil
}

/// Whether the updater's lock folder stands.
pub fn update_lock_stands(scene: Scene) -> Bool {
  simplifile.is_directory(update_lock_path(scene)) == Ok(True)
}

/// Plants the three values `load_environment` requires, as env.sh sets them.
pub fn plant_environment(scene: Scene) -> Nil {
  plant_home_file(
    scene:,
    name: "env.sh",
    text: "GENESIS_PLAY_ADDRESS=192.0.2.1\nGENESIS_PLAY_ACCOUNT=planted\nGENESIS_PLAY_PGPASSWORD=planted\n",
  )
}

/// The last line of a run's output that is not empty, `""` when it printed none.
pub fn last_line(ran ran: Ran) -> String {
  let lines = list.filter(string.split(ran.output, "\n"), fn(l) { l != "" })
  result.unwrap(list.last(lines), "")
}

/// The status a `run_library` run ended with, from its last line.
pub fn returned(ran ran: Ran) -> Result(Int, Nil) {
  case string.split_once(last_line(ran), "returned ") {
    Ok(#("", number)) -> int.parse(number)
    _ -> Error(Nil)
  }
}

/// The updater's log; empty when it wrote none.
pub fn log_of(scene: Scene) -> String {
  result.unwrap(simplifile.read(scene.home <> "/play-service.log"), "")
}

/// The path of the soak launcher's folder under the home.
pub fn soak_path(scene: Scene) -> String {
  scene.home <> "/soak"
}

/// Plants the soak's lock folder (`soak/run.lock`), with its owner file when
/// there is some.
pub fn plant_soak_lock(scene scene: Scene, owner owner: Option(String)) -> Nil {
  plant_lock(soak_path(scene) <> "/run.lock", owner)
}

/// The lines as a file holds them: each ended by a newline.
pub fn file_of(lines: List(String)) -> String {
  list.map(lines, fn(line) { line <> "\n" }) |> string.concat
}

/// Plants the soak's run folder `id` (under `soak/runs`) with its `events.log`,
/// `rss.log` and `alarms.log`, each line ended by a newline; a log with no
/// line is an empty file.
pub fn plant_soak_run(
  scene scene: Scene,
  id id: String,
  events events: List(String),
  rss rss: List(String),
  alarms alarms: List(String),
) -> Nil {
  let folder = "soak/runs/" <> id <> "/"
  plant_home_file(scene:, name: folder <> "events.log", text: file_of(events))
  plant_home_file(scene:, name: folder <> "rss.log", text: file_of(rss))
  plant_home_file(scene:, name: folder <> "alarms.log", text: file_of(alarms))
}

/// Every file and folder under `path` with its bytes (as hex) and its change
/// time, sorted by path: what a script that must only read leaves the same.
pub fn snapshot(path path: String) -> List(#(String, String)) {
  let assert Ok(names) = simplifile.read_directory(path)
  list.sort(names, string.compare)
  |> list.flat_map(fn(name) {
    let entry = path <> "/" <> name
    let assert Ok(info) = simplifile.file_info(entry)
    let changed = int.to_string(info.mtime_seconds)
    case simplifile.is_directory(entry) {
      Ok(True) -> [#(entry, "folder " <> changed), ..snapshot(path: entry)]
      _ -> {
        let assert Ok(bytes) = simplifile.read_bits(entry)
        [
          #(
            entry,
            "file "
              <> changed
              <> " "
              <> string.lowercase(bit_array.base16_encode(bytes)),
          ),
        ]
      }
    }
  })
}
