//// What `scripts/workflow/soak/install.sh` writes and runs: the launchd agent that starts
//// the launcher, run against a fake `launchctl` and a planted home, so the agent
//// of the machine is never touched. The play service's installer has no test; the expected
//// values are this installer's own header and the keys launchd reads in a plist.

import gleam/int
import gleam/list
import gleam/result
import gleam/string
import scripts/workflow/play_service/play_service_support.{type Scene, Answer} as support
import scripts/workflow/soak/soak_support as soak
import shellout
import simplifile
import tools/owned_test
import unitest

fn plant_remote(scene: Scene) -> Nil {
  support.plant(
    scene:,
    key: "git.remote",
    answer: Answer(
      exits: [0],
      output: "https://github.com/example/repository.git\n",
      error: "",
    ),
  )
}

fn launchctl_calls(scene: Scene) -> List(String) {
  support.calls(scene) |> list.filter(string.starts_with(_, "launchctl "))
}

pub fn the_soak_install_writes_a_launchd_agent_that_runs_the_launcher_at_load_and_each_interval_and_loads_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- soak.with_soak_scene
  plant_remote(scene)
  let user = soak.user_home(scene)
  let extra = [#("HOME", user)]
  let first = support.run_script(scene:, script: soak.installer, extra:)
  assert first.status == 0 as { "the install ran; it printed " <> first.output }
  let plist = user <> "/Library/LaunchAgents/com.genesis-prime.soak.plist"
  let assert Ok(text) = simplifile.read(plist) as "the agent's plist is written"
  list.each(
    [
      "<key>Label</key><string>com.genesis-prime.soak</string>",
      "<string>/bin/bash</string><string>"
        <> scene.home
        <> "/soak/bin/run.sh</string>",
      "<key>RunAtLoad</key><true/>",
      "<key>StartInterval</key><integer>300</integer>",
      "<key>StandardOutPath</key><string>"
        <> scene.home
        <> "/soak.launchd.log</string>",
      "<key>StandardErrorPath</key><string>"
        <> scene.home
        <> "/soak.launchd.log</string>",
    ],
    fn(line) {
      assert string.contains(text, line)
        as { "the plist holds " <> line <> "; it holds " <> text }
    },
  )
  let assert Ok(id) =
    shellout.command(run: "id", with: ["-u"], in: ".", opt: [])
  let domain = "gui/" <> string.trim(id)
  let launchctl = launchctl_calls(scene)
  assert launchctl
    == [
      "launchctl bootout " <> domain <> "/com.genesis-prime.soak",
      "launchctl bootstrap " <> domain <> " " <> plist,
    ]
    as {
      "the agent is unloaded, then loaded; the calls are "
      <> string.join(launchctl, " | ")
    }
  let copied = soak.soak_folder(scene) <> "/bin"
  list.each(["run.sh", "install.sh"], fn(script) {
    let installed = simplifile.read(copied <> "/" <> script)
    let original = simplifile.read("scripts/workflow/soak/" <> script)
    assert result.is_ok(installed) && installed == original
      as { script <> " is copied to " <> copied }
  })
  let config =
    result.unwrap(simplifile.read(soak.soak_folder(scene) <> "/config.sh"), "")
  assert string.contains(
    config,
    "remote='https://github.com/example/repository.git'",
  )
    as { "config.sh names the remote; it holds " <> config }
  let second = support.run_script(scene:, script: soak.installer, extra:)
  assert second.status == 0
    as { "the second install ran; it printed " <> second.output }
  let agents =
    result.unwrap(
      simplifile.read_directory(user <> "/Library/LaunchAgents"),
      [],
    )
  assert agents == ["com.genesis-prime.soak.plist"]
    as {
      "a second install leaves one plist; the folder holds "
      <> int.to_string(list.length(agents))
      <> ": "
      <> string.join(agents, ", ")
    }
  Nil
}

pub fn the_soak_install_gives_the_agent_the_folders_of_the_tools_the_launcher_calls_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- soak.with_soak_scene
  plant_remote(scene)
  let extra = [#("HOME", soak.user_home(scene))]
  let ran = support.run_script(scene:, script: soak.installer, extra:)
  assert ran.status == 0 as { "the install ran; it printed " <> ran.output }
  let assert Ok(text) =
    simplifile.read(
      soak.user_home(scene)
      <> "/Library/LaunchAgents/com.genesis-prime.soak.plist",
    )
  let path = "<key>PATH</key><string>" <> scene.fakes <> ":"
  assert string.contains(text, path)
    as {
      "the agent's PATH starts with the folder the install found erl, gleam, createdb and the rest in ("
      <> scene.fakes
      <> "); the plist holds "
      <> text
    }
}

pub fn the_soak_install_refuses_when_a_tool_the_launcher_calls_is_not_on_the_path_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- soak.with_soak_scene
  plant_remote(scene)
  let assert Ok(Nil) = simplifile.delete(scene.fakes <> "/erl")
  let user = soak.user_home(scene)
  let ran =
    support.run_script(scene:, script: soak.installer, extra: [
      #("HOME", user),
    ])
  assert ran.status == 1 as { "the install refused; it printed " <> ran.output }
  assert string.contains(ran.output, "erl")
    as { "the refusal names erl; it printed " <> ran.output }
  assert simplifile.is_file(
      user <> "/Library/LaunchAgents/com.genesis-prime.soak.plist",
    )
    != Ok(True)
    as "no agent is written for a launcher that cannot find Erlang"
  assert launchctl_calls(scene) == []
    as {
      "no agent is loaded; the calls are "
      <> string.join(support.calls(scene), " | ")
    }
}

pub fn the_soak_install_remove_unloads_the_agent_and_deletes_its_plist_and_scripts_and_keeps_the_runs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- soak.with_soak_scene
  plant_remote(scene)
  let user = soak.user_home(scene)
  let extra = [#("HOME", user)]
  let installed = support.run_script(scene:, script: soak.installer, extra:)
  assert installed.status == 0
    as { "the install ran; it printed " <> installed.output }
  support.plant_home_file(
    scene:,
    name: "soak/runs/earlier/server.log",
    text: "a log\n",
  )
  let removed =
    support.run_shell(
      scene:,
      commands: "/bin/bash " <> soak.installer <> " --remove",
      extra:,
    )
  assert removed.status == 0
    as { "the removal ran; it printed " <> removed.output }
  let plist = user <> "/Library/LaunchAgents/com.genesis-prime.soak.plist"
  assert simplifile.is_file(plist) == Ok(False)
    as "the agent's plist is deleted"
  assert simplifile.is_directory(soak.soak_folder(scene) <> "/bin") == Ok(False)
    as "the installed scripts are deleted"
  assert simplifile.is_file(
      soak.soak_folder(scene) <> "/runs/earlier/server.log",
    )
    == Ok(True)
    as "the runs the soak kept stay"
  let assert Ok(id) =
    shellout.command(run: "id", with: ["-u"], in: ".", opt: [])
  let domain = "gui/" <> string.trim(id)
  let launchctl = launchctl_calls(scene)
  assert list.last(launchctl)
    == Ok("launchctl bootout " <> domain <> "/com.genesis-prime.soak")
    as {
      "the last launchctl call unloads the agent; the calls are "
      <> string.join(launchctl, " | ")
    }
}
