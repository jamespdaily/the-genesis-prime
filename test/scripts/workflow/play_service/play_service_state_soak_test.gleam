//// `scripts/workflow/play_service/state.sh`'s soak lines: what the script prints of the
//// soak launcher's files (`scripts/workflow/soak/run.sh`: the lock folder
//// `run.lock` whose owner file holds the launcher's process id, the run folders
//// `runs/<id>` with their `events.log`, `rss.log` and `alarms.log`, and the
//// files `last_line`, `failure` and `cooldown`), against a planted home. The
//// script prints facts and judges nothing: the card's rule
//// (`tools/dashboard/soak_reading`) does. The Podman machine is down in every
//// row, so no container is asked.

import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import scripts/workflow/play_service/play_service_support.{type Ran, type Scene} as support
import scripts/workflow/soak/soak_support
import shellout
import simplifile
import tools/owned_test
import unitest

/// The one event line the running rows plant.
const started = "t=1796463236 server started"

/// The lines of a run that start with `soak`, in the order printed, with
/// `soak_now` left out (the clock differs at every read).
fn soak_lines(ran: Ran) -> List(#(String, String)) {
  string.split(ran.output, "\n")
  |> list.filter_map(string.split_once(_, "="))
  |> list.filter(fn(line) {
    string.starts_with(line.0, "soak") && line.0 != "soak_now"
  })
}

/// A run folder whose log `log` (`events.log`, `rss.log` or `alarms.log`) holds a
/// line and no one may read.
fn plant_unreadable_log(scene: Scene, log: String) -> Nil {
  support.plant_soak_run(
    scene:,
    id: "2026-12-05-043324",
    events: [started],
    rss: ["rss t=1796463509 mib=1996"],
    alarms: ["t=1796436272 memory-growth: rss grew"],
  )
  let assert Ok(Nil) =
    simplifile.set_permissions_octal(
      support.soak_path(scene) <> "/runs/2026-12-05-043324/" <> log,
      0o000,
    )
  Nil
}

/// What the script prints when `log` of the run folder above cannot be read.
fn unreadable_log_lines(log: String) -> List(#(String, String)) {
  [
    #("soak", "unreadable"),
    #("soak_reason", log <> " in 2026-12-05-043324 could not be read"),
  ]
}

/// Starts a process that runs `command` in the background, and returns its
/// process id once `ps` names the command by `word`.
fn start(command command: String, word word: String) -> Int {
  let assert Ok(output) =
    shellout.command(
      run: "/bin/sh",
      with: [
        "-c",
        command
          <> " >/dev/null 2>&1 </dev/null & pid=$!; n=0; "
          <> "until ps -o command= -p $pid | grep -q '"
          <> word
          <> "' || [ $n -ge 250 ]; do sleep 0.02; n=$((n + 1)); done; echo $pid",
      ],
      in: ".",
      opt: [],
    )
    as "the shell started the process"
  let assert Ok(pid) = int.parse(string.trim(output))
  assert support.alive(pid) as "the process runs"
  pid
}

/// A launcher that runs until its hold file is gone: a script named `run.sh`,
/// as the real launcher is, so `ps` names it as the real one's command does.
/// The scene's folder is removed after the test, and the hold with it.
fn start_launcher(scene: Scene) -> Int {
  let folder = scene.folder <> "/launcher"
  let hold = folder <> "/hold"
  let script = folder <> "/run.sh"
  let assert Ok(Nil) = simplifile.create_directory_all(folder)
  let assert Ok(Nil) = simplifile.write(hold, "")
  let assert Ok(Nil) =
    simplifile.write(
      script,
      "#!/bin/bash\nwhile [ -e \"$1\" ]; do sleep 0.2; done\n",
    )
  let assert Ok(Nil) = simplifile.set_permissions_octal(script, 0o755)
  start(command: "'" <> script <> "' '" <> hold <> "'", word: "/run.sh")
}

/// A row: its scene's plants and the soak lines the read prints (every one, in
/// order, `soak_now` aside).
type Row {
  Row(name: String, plant: fn(Scene) -> Nil, prints: List(#(String, String)))
}

fn check(row: Row) -> Nil {
  use scene <- support.with_scene
  support.machine_down(scene)
  row.plant(scene)
  let ran = support.run_state(scene, [])
  assert ran.status == 0 as { row.name <> ": the script ended " <> ran.output }
  assert soak_lines(ran) == row.prints as { row.name <> ": " <> ran.output }
}

/// A launcher's lock whose owner file holds `pid`.
fn lock_owned_by(pid: Int) -> fn(Scene) -> Nil {
  fn(scene) {
    support.plant_soak_lock(scene:, owner: Some(int.to_string(pid) <> "\n"))
  }
}

fn plant_a_folder(scene: Scene) -> Nil {
  support.plant_home_file(scene:, name: "soak/last_line", text: "")
}

pub fn state_sh_prints_the_soak_run_the_way_its_folder_and_lock_say_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let ended = support.ended_pid()
  let rows = [
    Row("no soak folder", fn(_) { Nil }, [#("soak", "missing")]),
    Row("a soak folder with nothing in it", plant_a_folder, [
      #("soak", "read"),
      #("soak_lock", "free"),
      #("soak_last_line", ""),
    ]),
    Row(
      "a lock folder with no owner, young",
      fn(scene) {
        plant_a_folder(scene)
        support.plant_soak_lock(scene:, owner: None)
        support.make_young(path: support.soak_path(scene) <> "/run.lock")
      },
      [#("soak", "read"), #("soak_lock", "taking"), #("soak_last_line", "")],
    ),
    Row(
      "a lock folder with no owner, old",
      fn(scene) {
        plant_a_folder(scene)
        support.plant_soak_lock(scene:, owner: None)
        support.make_old(path: support.soak_path(scene) <> "/run.lock")
      },
      [#("soak", "read"), #("soak_lock", "stale"), #("soak_last_line", "")],
    ),
    Row(
      "an owner that has ended",
      fn(scene) {
        plant_a_folder(scene)
        lock_owned_by(ended)(scene)
      },
      [
        #("soak", "read"),
        #("soak_lock", "stale"),
        #("soak_lock_pid", int.to_string(ended)),
        #("soak_last_line", ""),
      ],
    ),
    Row(
      "the launcher's last line, whole, with an equals sign in it",
      fn(scene) {
        support.plant_home_file(
          scene:,
          name: "soak/last_line",
          text: "run 2026-12-05-043324 starts: 2 bots of 30 minutes, ports=16600",
        )
      },
      [
        #("soak", "read"),
        #("soak_lock", "free"),
        #(
          "soak_last_line",
          "run 2026-12-05-043324 starts: 2 bots of 30 minutes, ports=16600",
        ),
      ],
    ),
    Row(
      "a failure and a cooldown",
      fn(scene) {
        support.plant_home_file(scene:, name: "soak/failure", text: "port")
        support.plant_home_file(
          scene:,
          name: "soak/cooldown",
          text: "1796494481\n",
        )
      },
      [
        #("soak", "read"),
        #("soak_lock", "free"),
        #("soak_cooldown", "1796494481"),
        #("soak_failure", "port"),
        #("soak_last_line", ""),
      ],
    ),
    Row(
      "the newest run folder by name, then the one before it, and no third",
      fn(scene) {
        support.plant_soak_run(
          scene:,
          id: "2026-12-04-075102",
          events: ["t=1796388670 prepare failed for bot 1"],
          rss: [],
          alarms: [],
        )
        support.plant_soak_run(
          scene:,
          id: "2026-12-05-010011",
          events: [
            "t=1796450448 server started",
            "t=1796462888 stop asked: live lock",
            "t=1796462893 bot 1 ended",
          ],
          rss: [
            "rss t=1796450728 mib=1668",
            "rss t=1796450788 mib=1700",
            "rss t=1796462834 mib=254",
          ],
          alarms: [],
        )
        support.plant_soak_run(
          scene:,
          id: "2026-12-05-043324",
          events: [started, "t=1796463504 bot 1 started"],
          rss: ["rss t=1796463509 mib=1996", "rss t=1796490819 mib=200"],
          alarms: [
            "t=1796436272 memory-growth: rss grew: 177 MiB at t=1796436270, over 15 percent above the first quiet sample, 103 MiB",
          ],
        )
      },
      [
        #("soak", "read"),
        #("soak_lock", "free"),
        #("soak_last_line", ""),
        #("soak_run", "2026-12-05-043324"),
        #("soak_event", started),
        #("soak_event", "t=1796463504 bot 1 started"),
        #("soak_rss_first", "rss t=1796463509 mib=1996"),
        #("soak_rss_last", "rss t=1796490819 mib=200"),
        #(
          "soak_alarm",
          "t=1796436272 memory-growth: rss grew: 177 MiB at t=1796436270, over 15 percent above the first quiet sample, 103 MiB",
        ),
        #("soak_run", "2026-12-05-010011"),
        #("soak_event", "t=1796450448 server started"),
        #("soak_event", "t=1796462888 stop asked: live lock"),
        #("soak_event", "t=1796462893 bot 1 ended"),
        #("soak_rss_first", "rss t=1796450728 mib=1668"),
        #("soak_rss_last", "rss t=1796462834 mib=254"),
      ],
    ),
    Row(
      "a run folder with no log in it",
      fn(scene) {
        support.plant_home_file(
          scene:,
          name: "soak/runs/2026-12-05-043324/server.log",
          text: "",
        )
      },
      [
        #("soak", "read"),
        #("soak_lock", "free"),
        #("soak_last_line", ""),
        #("soak_run", "2026-12-05-043324"),
      ],
    ),
    Row(
      "an events file that cannot be read is a soak that could not be read",
      plant_unreadable_log(_, "events.log"),
      unreadable_log_lines("events.log"),
    ),
    Row(
      "a memory file that cannot be read is a soak that could not be read",
      plant_unreadable_log(_, "rss.log"),
      unreadable_log_lines("rss.log"),
    ),
    Row(
      "an alarms file that cannot be read is a soak that could not be read",
      plant_unreadable_log(_, "alarms.log"),
      unreadable_log_lines("alarms.log"),
    ),
  ]
  list.each(rows, check)

  // The lock is held when its owner is a live process whose command is a
  // `run.sh`, as the launcher's is.
  use scene <- support.with_scene
  support.machine_down(scene)
  plant_a_folder(scene)
  let launcher = start_launcher(scene)
  lock_owned_by(launcher)(scene)
  let ran = support.run_state(scene, [])
  soak_support.end_process(launcher)
  assert soak_lines(ran)
    == [
      #("soak", "read"),
      #("soak_lock", "held"),
      #("soak_lock_pid", int.to_string(launcher)),
      #("soak_last_line", ""),
    ]
    as { "a live launcher holds the lock: " <> ran.output }
}

pub fn state_sh_ignores_a_last_line_with_no_newline_and_prints_the_whole_line_before_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let one = "rss t=1796463509 mib=1996"
  let two = "rss t=1796463569 mib=1999"
  let run = fn(name, events, rss, alarms, prints) {
    Row(
      name,
      fn(scene) {
        support.plant_home_file(
          scene:,
          name: "soak/runs/2026-12-05-043324/events.log",
          text: events,
        )
        support.plant_home_file(
          scene:,
          name: "soak/runs/2026-12-05-043324/rss.log",
          text: rss,
        )
        support.plant_home_file(
          scene:,
          name: "soak/runs/2026-12-05-043324/alarms.log",
          text: alarms,
        )
      },
      list.flatten([
        [
          #("soak", "read"),
          #("soak_lock", "free"),
          #("soak_last_line", ""),
          #("soak_run", "2026-12-05-043324"),
        ],
        prints,
      ]),
    )
  }
  let rows = [
    run(
      "a cut memory line after two whole ones",
      started <> "\n",
      one <> "\n" <> two <> "\nrss t=1796463629 mi",
      "",
      [
        #("soak_event", started),
        #("soak_rss_first", one),
        #("soak_rss_last", two),
      ],
    ),
    run(
      "a memory file that is one cut line",
      started <> "\n",
      "rss t=1796",
      "",
      [
        #("soak_event", started),
      ],
    ),
    run(
      "a memory file of one whole line, then a cut one",
      started <> "\n",
      one <> "\nrss t=1",
      "",
      [
        #("soak_event", started),
        #("soak_rss_first", one),
        #("soak_rss_last", one),
      ],
    ),
    run(
      "a cut events line after two whole ones",
      started <> "\nt=1796463504 bot 1 started\nt=1796463600 stop as",
      "",
      "",
      [#("soak_event", started), #("soak_event", "t=1796463504 bot 1 started")],
    ),
    run(
      "an events file that is one cut line",
      "t=1796463236 server st",
      "",
      "",
      [],
    ),
    run("an empty events file", "", one <> "\n", "", [
      #("soak_rss_first", one),
      #("soak_rss_last", one),
    ]),
    run(
      "a cut alarm line after a whole one",
      started <> "\n",
      "",
      "t=1796436272 memory-growth: rss grew\nt=1796436300 error-rep",
      [
        #("soak_event", started),
        #("soak_alarm", "t=1796436272 memory-growth: rss grew"),
      ],
    ),
  ]
  list.each(rows, check)
}

pub fn a_lock_owner_that_is_another_program_is_not_a_held_lock_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let planted = fn(scene: Scene, pid: Int) {
    plant_a_folder(scene)
    lock_owned_by(pid)(scene)
  }
  let expected = fn(pid: Int) {
    [
      #("soak", "read"),
      #("soak_lock", "stale"),
      #("soak_lock_pid", int.to_string(pid)),
      #("soak_last_line", ""),
    ]
  }

  // A pid the system gave to a `sleep` after the launcher's ended.
  use scene <- support.with_scene
  support.machine_down(scene)
  let sleeper = start(command: "sleep 30", word: "sleep")
  planted(scene, sleeper)
  let ran = support.run_state(scene, [])
  assert support.alive(sleeper) as "the sleep runs while the script reads"
  soak_support.end_process(sleeper)
  assert soak_lines(ran) == expected(sleeper)
    as { "an owner that is a sleep: " <> ran.output }

  // The test's own VM is alive too, and is no launcher.
  let own = support.os_pid()
  planted(scene, own)
  let ran = support.run_state(scene, [])
  assert soak_lines(ran) == expected(own)
    as { "an owner that is the test's VM: " <> ran.output }
}

pub fn state_sh_prints_the_age_inputs_on_one_clock_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- support.with_scene
  support.machine_down(scene)
  let before = support.epoch_seconds()
  let planted = before - 1000
  let line = "rss t=" <> int.to_string(planted) <> " mib=300"
  support.plant_soak_run(
    scene:,
    id: "2026-12-05-043324",
    events: ["t=" <> int.to_string(planted - 60) <> " server started"],
    rss: [line],
    alarms: [],
  )
  let ran = support.run_state(scene, [])
  let after = support.epoch_seconds()
  let report = support.report(ran)
  let assert Ok(now_text) = dict.get(report, "soak_now") as ran.output
  let assert Ok(now) = int.parse(now_text) as { "a number: " <> now_text }
  assert before <= now && now <= after
    as {
      "the clock read between "
      <> int.to_string(before)
      <> " and "
      <> int.to_string(after)
      <> ": "
      <> now_text
    }
  assert dict.get(report, "soak_rss_last") == Ok(line) as ran.output
  // The age the rule takes is `soak_now` minus the line's `t=`.
  let age = now - planted
  assert age >= 1000 && age <= 1000 + { after - before }
    as { "the age: " <> int.to_string(age) }
}
