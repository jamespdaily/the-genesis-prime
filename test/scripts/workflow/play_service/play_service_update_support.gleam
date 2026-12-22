//// Scenes for runs of the whole `update.sh` of `scripts/workflow/play_service`
//// from `$state/bin`, the way launchd runs it: the fake `podman` and `gh` of
//// `play_service_support`, a bare repository as the remote that holds the
//// commits a test pushes (real `git`), and an installed copy of the repository's
//// own scripts. A commit's scripts are the repository's scripts placed in a
//// folder of the test's choice, with edits to its `update.sh` that stand for a
//// commit that changed the updater.

import gleam/list
import gleam/result
import gleam/string
import scripts/workflow/play_service/play_service_support.{
  type Ran, type Scene, Answer,
} as support
import shellout
import simplifile

/// What the replaced server container does after a deploy.
pub type Server {
  ComesUp
  DoesNotComeUp
}

/// An edit of a script's text.
pub type Edit =
  fn(String) -> String

/// The commit the server container runs before the run.
pub const old_revision = "1111111111111111111111111111111111111111"

const address = "192.0.2.1"

const source_folder = "scripts/workflow/play_service"

/// The folder the installed copy of the scripts is in.
pub fn installed_folder(scene: Scene) -> String {
  scene.home <> "/play-service/bin"
}

fn remote_path(scene: Scene) -> String {
  scene.folder <> "/remote.git"
}

fn read(path: String) -> String {
  let assert Ok(text) = simplifile.read(path) as { "readable: " <> path }
  text
}

fn replace_once(text: String, from: String, to: String) -> String {
  let edited = string.replace(text, from, to)
  assert edited != text as { "the script holds " <> from }
  edited
}

/// The script with its migration entrypoint in another place of the image.
pub fn moved_entrypoint(text: String) -> String {
  replace_once(
    text,
    "/migrate/scripts/data/apply_migrations.sh",
    "/migrate/moved/apply_migrations.sh",
  )
}

/// The script that writes a line to `$home/copy_runs` at the start of each of
/// its runs.
pub fn counting_its_runs(text: String) -> String {
  replace_once(
    text,
    "forget_closed_wait\nalert_stale_stands\n",
    "echo copy >>\"$home/copy_runs\"\nforget_closed_wait\nalert_stale_stands\n",
  )
}

/// The script that, when it runs, moves the remote's `main` to `commit`: a
/// commit that merged between two reads of the remote.
pub fn moving_main_to(commit: String) -> Edit {
  fn(text) {
    replace_once(
      text,
      "\nmain_commit=\nif ",
      "\ngit -C \"$remote\" update-ref refs/heads/main "
        <> commit
        <> "\nmain_commit=\nif ",
    )
  }
}

/// The files with the launcher's server start marked `launcher=TAG`: a
/// launcher that differs from another commit's.
pub fn launcher_marked(
  files: List(#(String, String)),
  tag: String,
) -> List(#(String, String)) {
  list.map(files, fn(file) {
    case string.ends_with(file.0, "/lib.sh") {
      True -> #(
        file.0,
        replace_once(
          file.1,
          "--label \"genesis.revision=$revision\"",
          "--label launcher="
            <> tag
            <> " --label \"genesis.revision=$revision\"",
        ),
      )
      False -> file
    }
  })
}

/// The script with a syntax error at its end.
pub fn broken(text: String) -> String {
  text <> "\nif then\n"
}

fn script_names() -> List(String) {
  let assert Ok(names) = simplifile.read_directory(source_folder)
  list.filter(names, string.ends_with(_, ".sh")) |> list.sort(string.compare)
}

fn edited_scripts(edits: List(Edit)) -> List(#(String, String)) {
  list.map(script_names(), fn(name) {
    let text = read(source_folder <> "/" <> name)
    case name {
      "update.sh" -> #(
        name,
        list.fold(edits, text, fn(text, edit) { edit(text) }),
      )
      _ -> #(name, text)
    }
  })
}

/// The files of a commit that holds the repository's play-service scripts in
/// `folder`, `update.sh` edited, and a Containerfile with the sources it copies.
pub fn commit_files(
  folder folder: String,
  edits edits: List(Edit),
) -> List(#(String, String)) {
  list.append(
    list.map(edited_scripts(edits), fn(script) {
      #(folder <> "/" <> script.0, script.1)
    }),
    [
      #("release/Containerfile", "FROM scratch\nCOPY src src\n"),
      #("src/a", "a\n"),
    ],
  )
}

fn git(folder: String, arguments: List(String)) -> String {
  let assert Ok(output) =
    shellout.command(
      run: "git",
      with: list.append(
        [
          "-c",
          "user.name=test",
          "-c",
          "user.email=test@example.com",
          "-c",
          "commit.gpgsign=false",
        ],
        arguments,
      ),
      in: folder,
      opt: [],
    )
    as { "git " <> string.join(arguments, " ") }
  output
}

/// Makes a commit of these files and moves the remote's `main` to it; gives its
/// id.
pub fn push_commit(
  scene scene: Scene,
  files files: List(#(String, String)),
) -> String {
  let work = scene.folder <> "/work"
  result.unwrap(simplifile.delete(work), Nil)
  list.each(files, fn(file) {
    support.write_executable(work <> "/" <> file.0, file.1)
  })
  git(work, ["init", "-q"])
  git(work, ["add", "-A"])
  git(work, ["commit", "-q", "-m", "c"])
  git(work, ["push", "-q", remote_path(scene), "+HEAD:refs/heads/main"])
  string.trim(git(work, ["rev-parse", "HEAD"]))
}

/// Plants everything a run of `update.sh` reads or calls: the environment and
/// config files, the client's folders, the remote, the fakes' answers, a
/// running Postgres and server container of `old_revision`, a passed check run,
/// and the installed copy of the repository's scripts with `installed_edits`
/// applied to its `update.sh`.
pub fn prepare(
  scene scene: Scene,
  installed_edits installed_edits: List(Edit),
  server server: Server,
) -> Nil {
  let quiet = support.quiet
  support.plant_environment(scene)
  support.plant_home_file(
    scene:,
    name: "play-service/config.sh",
    text: "remote=" <> remote_path(scene) <> "\nrepository=owner/repository\n",
  )
  support.plant_home_file(scene:, name: "tables/table", text: "table\n")
  support.plant_home_file(scene:, name: "terrain/terrain", text: "terrain\n")
  git(scene.folder, ["init", "-q", "--bare", remote_path(scene)])
  list.each(edited_scripts(installed_edits), fn(script) {
    support.write_executable(
      installed_folder(scene) <> "/" <> script.0,
      script.1,
    )
  })
  support.plant(scene:, key: support.info, answer: quiet)
  support.plant(scene:, key: "network.exists", answer: quiet)
  support.plant(scene:, key: support.ready, answer: quiet)
  support.plant_status(
    scene:,
    name: support.database_container,
    status: "running",
  )
  support.plant(
    scene:,
    key: "running." <> support.database_container,
    answer: Answer(..quiet, output: "true\n"),
  )
  let #(status, log) = case server {
    ComesUp -> #("running 0 0", "genesis serves the STS login\n")
    DoesNotComeUp -> #("exited 1 0", "starting\n")
  }
  support.plant_container(
    scene:,
    name: support.server_container,
    status:,
    labels: old_revision <> " " <> address <> " true",
  )
  support.plant_container_log(scene:, name: support.server_container, text: log)
  support.plant(
    scene:,
    key: "image.exists",
    answer: Answer(..quiet, exits: [1, 0]),
  )
  list.each(
    [
      "build",
      "scan",
      "tag",
      "migrate",
      "server",
      "images",
      "image.prune",
      "rmi",
    ],
    fn(key) { support.plant(scene:, key:, answer: quiet) },
  )
  plant_checks(scene:, exit: 0, output: "completed:success\n")
  plant_login(scene:, exit: 0, output: "planted-token\n")
}

/// Plants what the fake `gh auth token --user LOGIN` does: its exit status and
/// the token it prints.
pub fn plant_login(
  scene scene: Scene,
  exit exit: Int,
  output output: String,
) -> Nil {
  support.plant(
    scene:,
    key: "token",
    answer: Answer(exits: [exit], output:, error: ""),
  )
}

/// Plants the failed-deploy alert's two settings in `env.sh`, and a fake `curl`
/// that answers 200, so a posted alert is a call of the fakes and nothing leaves
/// the machine.
pub fn plant_alerts(scene: Scene) -> Nil {
  support.write_executable(
    scene.fakes <> "/curl",
    read("test/scripts/workflow/play_service/play_service_fake_tool.sh"),
  )
  support.plant(
    scene:,
    key: "curl",
    answer: Answer(exits: [0], output: "200", error: ""),
  )
  support.plant_home_file(
    scene:,
    name: "alert-token",
    text: "DISCORD_BOT_TOKEN=planted\n",
  )
  let environment = scene.home <> "/env.sh"
  support.plant_home_file(
    scene:,
    name: "env.sh",
    text: read(environment)
      <> "GENESIS_PLAY_ALERT_CHANNEL=1\nGENESIS_PLAY_ALERT_TOKEN_FILE="
      <> scene.home
      <> "/alert-token\n",
  )
}

/// The alerts posted, in order: each `curl` call, which holds the message.
pub fn alerts(scene: Scene) -> List(String) {
  list.filter(support.calls(scene), string.starts_with(_, "curl "))
}

/// Makes every `podman build` fail, so no image of the commit ever exists.
pub fn plant_failing_build(scene: Scene) -> Nil {
  support.plant(
    scene:,
    key: "image.exists",
    answer: Answer(..support.quiet, exits: [1]),
  )
  support.plant(
    scene:,
    key: "build",
    answer: Answer(exits: [1], output: "", error: "no space\n"),
  )
}

/// Makes the check of a built image fail, so the image must not be used.
pub fn plant_refused_image(scene: Scene) -> Nil {
  support.plant(
    scene:,
    key: "scan",
    answer: Answer(..support.quiet, exits: [1]),
  )
}

/// Makes a live session take the live lock while `podman build` runs.
pub fn plant_live_lock_during_build(scene: Scene) -> Nil {
  let assert Ok(Nil) =
    simplifile.write(scene.fakes <> "/answers/build.livelock", "")
  Nil
}

/// Plants the server container of `old_revision` as stopped: its labels say it
/// does not run. A server started again afterwards answers as `prepare` planted.
pub fn plant_stopped_server(scene: Scene) -> Nil {
  support.plant(
    scene:,
    key: support.labels(support.server_container),
    answer: Answer(
      ..support.quiet,
      output: old_revision <> " " <> address <> " false\n",
    ),
  )
}

/// Plants what the fake `gh` answers to any call: its exit status and what it
/// prints.
pub fn plant_checks(
  scene scene: Scene,
  exit exit: Int,
  output output: String,
) -> Nil {
  support.plant(
    scene:,
    key: "checks",
    answer: Answer(exits: [exit], output:, error: ""),
  )
}

/// One run of the installed `update.sh`.
pub fn run_update(scene: Scene) -> Ran {
  run_update_with(scene, [])
}

/// One run of the installed `update.sh` with these extra environment variables.
pub fn run_update_with(scene: Scene, extra: List(#(String, String))) -> Ran {
  support.run_script(
    scene:,
    script: installed_folder(scene) <> "/update.sh",
    extra: list.append(
      [
        #("GENESIS_PLAY_UP_SECONDS", "2"),
        #("GENESIS_PLAY_POLL_SECONDS", "0"),
      ],
      extra,
    ),
  )
}

/// What a failed assertion about a run shows: its output, the log and the calls.
pub fn story(scene: Scene, ran: Ran) -> String {
  ran.output
  <> "\n"
  <> support.log_of(scene)
  <> "\n"
  <> string.join(support.calls(scene), "\n")
}

/// Whether a call of the fakes holds this text.
pub fn called(scene scene: Scene, text text: String) -> Bool {
  list.any(support.calls(scene), string.contains(_, text))
}

/// The installed scripts, by name, with their text.
pub fn installed_files(scene: Scene) -> List(#(String, String)) {
  let folder = installed_folder(scene)
  let assert Ok(names) = simplifile.read_directory(folder)
  list.sort(names, string.compare)
  |> list.map(fn(name) { #(name, read(folder <> "/" <> name)) })
}

/// The seconds of the last change of each installed script.
pub fn installed_times(scene: Scene) -> List(Int) {
  let folder = installed_folder(scene)
  list.map(installed_files(scene), fn(file) {
    let assert Ok(info) = simplifile.file_info(folder <> "/" <> file.0)
    info.mtime_seconds
  })
}

/// Makes each installed script over a minute old.
pub fn age_installed(scene: Scene) -> Nil {
  list.each(installed_files(scene), fn(file) {
    support.make_old(path: installed_folder(scene) <> "/" <> file.0)
  })
}

/// How many runs of a script that `counting_its_runs` edited wrote their line.
pub fn counted_runs(scene: Scene) -> Int {
  result.unwrap(simplifile.read(scene.home <> "/copy_runs"), "")
  |> string.split("\n")
  |> list.filter(fn(line) { line != "" })
  |> list.length
}

/// The folders the scripts are staged in, which a run removes.
pub fn staging_folders(scene: Scene) -> List(String) {
  let assert Ok(names) =
    simplifile.read_directory(scene.home <> "/play-service")
  list.filter(names, string.starts_with(_, "scripts."))
}

/// How many times the log holds this text.
pub fn log_count(scene scene: Scene, text text: String) -> Int {
  list.length(string.split(support.log_of(scene), text)) - 1
}
