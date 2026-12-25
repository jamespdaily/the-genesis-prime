//// What `scripts/workflow/play_service/install.sh` writes into the launchd agent,
//// run against a planted home and fake tools, `launchctl` among them, so the agent
//// of the machine is never touched.
////
//// launchd ends every process left in a job's process group when the job ends,
//// unless the job sets `AbandonProcessGroup`. `podman machine start` leaves the
//// machine's two processes in the group of the run that started it, so without the
//// key the machine stops with the run. Measured on the Mac with a throwaway job
//// whose child was `sleep 300`: the child was gone after the job ended without the
//// key, and alive with it.

import gleam/list
import gleam/string
import scripts/workflow/play_service/play_service_support.{Answer} as support
import scripts/workflow/play_service/play_service_update_support as update
import simplifile
import tools/owned_test
import unitest

pub fn the_agent_the_installer_writes_keeps_the_processes_a_run_started_alive_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  list.each(["launchctl", "git", "psql", "pg_dump"], support.plant_tool(
    scene:,
    name: _,
  ))
  // The real launchctl is on the run's PATH after the fakes: nothing runs unless
  // the fake is the one found.
  let found =
    support.run_shell(scene:, commands: "command -v launchctl", extra: [])
  assert string.trim(found.output) == scene.fakes <> "/launchctl"
  support.plant_environment(scene)
  let quiet = support.quiet
  support.plant_database_up(scene)
  support.plant(scene:, key: "launchctl", answer: quiet)
  update.plant_login(scene:, exit: 0, output: "planted-token\n")
  support.plant(
    scene:,
    key: "git.remote",
    answer: Answer(
      ..quiet,
      output: "https://github.com/example/repository.git\n",
    ),
  )
  // The play database holds tables, so nothing is seeded.
  support.plant(scene:, key: "psql", answer: Answer(..quiet, output: "5\n"))
  let user = scene.folder <> "/user"
  let ran =
    support.run_script(
      scene:,
      script: "scripts/workflow/play_service/install.sh",
      extra: [#("HOME", user)],
    )
  assert ran.status == 0 as { "the install ran; it printed " <> ran.output }
  let assert Ok(plist) =
    simplifile.read(
      user <> "/Library/LaunchAgents/com.genesis-prime.play-service.plist",
    )
    as "the agent's plist is written"
  assert string.contains(plist, "<key>AbandonProcessGroup</key><true/>")
    as { "the plist holds the key; it holds " <> plist }
}
