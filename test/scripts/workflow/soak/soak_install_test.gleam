//// What `scripts/workflow/soak/install.sh` writes and runs: the launchd agent that starts
//// the launcher, run against a fake `launchctl` and a planted home, so the agent
//// of the machine is never touched. The play service's installer has no test; the expected
//// values are this installer's own header and the keys launchd reads in a plist.

import gleam/int
import gleam/list
import gleam/result
import gleam/string
import scripts/workflow/play_service/play_service_support.{Answer} as support
import scripts/workflow/soak/soak_support as soak
import shellout
import simplifile
import tools/owned_test

pub fn the_soak_install_writes_a_launchd_agent_that_runs_the_launcher_at_load_and_each_interval_and_loads_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use scene <- soak.with_soak_scene
  support.plant(
    scene:,
    key: "git.remote",
    answer: Answer(
      exits: [0],
      output: "https://github.com/example/repository.git\n",
      error: "",
    ),
  )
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
  let launchctl =
    support.calls(scene) |> list.filter(string.starts_with(_, "launchctl "))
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
