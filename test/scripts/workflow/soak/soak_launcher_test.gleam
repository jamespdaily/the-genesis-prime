//// What the soak launcher (`scripts/workflow/soak/run.sh`) decides at each start and stop,
//// run against the fake tools of `soak_support` and planted files: no Postgres, no
//// Erlang, no Podman. The expected values are the launcher's own header (what it does in each
//// state) and the issue's failure table; the words the log and `events.log` hold are the
//// launcher's own, which `soak_alarm` reads (`server ended`, `bot N ended early`, `stop asked`).

import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/string
import platform/store/account_store_support
import scripts/workflow/play_service/play_service_support.{
  type Ran, type Scene, Answer,
} as support
import scripts/workflow/play_service/play_service_update_support as update
import scripts/workflow/soak/soak_support as soak
import simplifile
import support/character_support
import support/number_support
import support/recording_support
import tools/owned_test
import unitest

/// One row of the table: a failure-table row and the scene it runs in.
type Row {
  Row(name: String, check: fn(Scene) -> Nil)
}

fn each_row(rows: List(Row)) -> Nil {
  list.each(rows, fn(row) {
    use scene <- soak.with_soak_scene
    row.check(scene)
  })
}

fn exited(ran ran: Ran, status status: Int, row row: String) -> Nil {
  assert ran.status == status
    as { row <> ": the launcher's status; it printed " <> ran.output }
}

fn says(scene scene: Scene, words words: String, row row: String) -> Nil {
  assert string.contains(soak.log_of(scene), words)
    as {
      row
      <> ": the log holds \""
      <> words
      <> "\"; it holds "
      <> soak.log_of(scene)
    }
}

fn event(scene scene: Scene, words words: String, row row: String) -> Nil {
  assert string.contains(soak.run_file(scene:, name: "events.log"), words)
    as {
      row
      <> ": events.log holds \""
      <> words
      <> "\"; it holds "
      <> soak.run_file(scene:, name: "events.log")
    }
}

fn no_tool_called(scene scene: Scene, row row: String) -> Nil {
  assert support.calls(scene) == []
    as {
      row
      <> ": no tool was called; the calls are "
      <> string.join(support.calls(scene), " | ")
    }
}

fn every_process_ended(pids pids: List(Int), row row: String) -> Nil {
  assert pids != [] as { row <> ": the fake recorded a process" }
  assert list.all(pids, fn(pid) { !support.alive(pid) })
    as { row <> ": the launcher ended every process it started" }
}

pub fn the_soak_launcher_decides_each_start_and_stop_case_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let alive = support.os_pid()
  let dead = support.ended_pid()
  each_row([
    Row("lock held by a running launcher", fn(scene) {
      let row = "lock held by a running launcher"
      support.plant_home_file(
        scene:,
        name: "soak/run.lock/owner",
        text: int.to_string(alive) <> "\n",
      )
      let ran = soak.run(scene:, extra: [])
      exited(ran:, status: 0, row:)
      says(scene:, words: "another soak runs", row:)
      no_tool_called(scene:, row:)
      assert simplifile.is_directory(soak.lock_folder(scene)) == Ok(True)
        as { row <> ": the running launcher's lock stays" }
    }),
    Row("stale lock taken over", fn(scene) {
      let row = "stale lock taken over"
      support.plant_home_file(
        scene:,
        name: "soak/run.lock/owner",
        text: int.to_string(dead) <> "\n",
      )
      support.plant(
        scene:,
        key: support.connections,
        answer: Answer(
          exits: [0],
          output: "beam 1 TCP *:16600 (LISTEN)\n",
          error: "",
        ),
      )
      let ran = soak.run(scene:, extra: [])
      says(
        scene:,
        words: "took over the lock of the ended run " <> int.to_string(dead),
        row:,
      )
      assert update.called(scene:, text: "lsof")
        as { row <> ": the run went on past the lock to the ports" }
      exited(ran:, status: 1, row:)
      assert simplifile.is_directory(soak.lock_folder(scene)) == Ok(False)
        as { row <> ": the lock is released at the end" }
    }),
    Row("live lock held at start", fn(scene) {
      let row = "live lock held at start"
      support.plant_live_lock(scene:, record: None)
      let ran = soak.run(scene:, extra: [])
      exited(ran:, status: 0, row:)
      says(scene:, words: "a live session holds", row:)
      no_tool_called(scene:, row:)
    }),
    Row("live lock appearing while it runs", fn(scene) {
      let row = "live lock appearing while it runs"
      soak.plant_serving_server(scene:)
      soak.plant_bot(scene:, number: 1, hold: True, status: 0)
      let ran =
        soak.run_until_stopped(scene:, extra: [], condition: fn() {
          soak.processes_started(scene:, keys: ["server", "bot.1"])
        })
      exited(ran:, status: 0, row:)
      event(scene:, words: "stop asked: live lock", row:)
      every_process_ended(
        pids: support.blocked_pids(scene:, key: "bot.1"),
        row:,
      )
      every_process_ended(
        pids: support.blocked_pids(scene:, key: "server"),
        row:,
      )
      assert !string.contains(
        soak.run_file(scene:, name: "events.log"),
        "server ended",
      )
        as {
          row <> ": a server the launcher stopped is not an alarm's server end"
        }
      assert simplifile.is_directory(soak.run_folder(scene)) == Ok(True)
        as { row <> ": the run folder is kept" }
      assert simplifile.is_directory(soak.lock_folder(scene)) == Ok(False)
        as { row <> ": the lock is released" }
    }),
    Row("held port", fn(scene) {
      let row = "held port"
      support.plant(
        scene:,
        key: support.connections,
        answer: Answer(
          exits: [0],
          output: "beam 1 TCP *:33115 (LISTEN)\n",
          error: "",
        ),
      )
      let ran = soak.run(scene:, extra: [])
      exited(ran:, status: 1, row:)
      says(scene:, words: "a port is held", row:)
      assert !update.called(scene:, text: "createdb")
        as { row <> ": nothing is copied once a port is held" }
      assert !update.called(scene:, text: "erl")
        as { row <> ": no server starts on a held port" }
    }),
    Row("no ready line", fn(scene) {
      let row = "no ready line"
      support.plant(
        scene:,
        key: "server",
        answer: Answer(exits: [0], output: "", error: ""),
      )
      let assert Ok(Nil) =
        simplifile.write(scene.fakes <> "/answers/server.hold", "")
      soak.plant_bot(scene:, number: 1, hold: True, status: 0)
      let ran = soak.run(scene:, extra: [#("GENESIS_SOAK_READY_SECONDS", "3")])
      exited(ran:, status: 1, row:)
      event(scene:, words: "server not ready", row:)
      every_process_ended(
        pids: support.blocked_pids(scene:, key: "server"),
        row:,
      )
      assert !update.called(scene:, text: "--prepared")
        as {
          row <> ": no bot starts against a server that never said it is ready"
        }
    }),
    Row("migration fails", fn(scene) {
      let row = "migration fails"
      support.plant(
        scene:,
        key: "migrate",
        answer: Answer(exits: [1], output: "", error: "migration 0007 failed\n"),
      )
      let ran = soak.run(scene:, extra: [])
      exited(ran:, status: 1, row:)
      says(scene:, words: "the migrations failed", row:)
      assert !update.called(scene:, text: "erl")
        as { row <> ": no server starts on a copy that did not migrate" }
    }),
    Row("build fails", fn(scene) {
      let row = "build fails"
      support.plant(
        scene:,
        key: "build",
        answer: Answer(exits: [1], output: "", error: "error: unknown type\n"),
      )
      let ran = soak.run(scene:, extra: [])
      exited(ran:, status: 1, row:)
      event(scene:, words: "build failed", row:)
      assert !update.called(scene:, text: "createdb")
        as { row <> ": no copy is made when the code does not build" }
    }),
    Row("server ends by itself", fn(scene) {
      let row = "server ends by itself"
      soak.plant_serving_server(scene:)
      soak.plant_bot(scene:, number: 1, hold: True, status: 0)
      support.plant_home_file(
        scene:,
        name: "soak/runs/" <> soak.run_id <> "/erl_crash.dump",
        text: "=erl_crash_dump:0.5\n",
      )
      let ran =
        soak.run_until(
          scene:,
          extra: [],
          condition: fn() {
            soak.processes_started(scene:, keys: ["server", "bot.1"])
          },
          then: fn() {
            list.each(support.blocked_pids(scene:, key: "server"), fn(pid) {
              soak.end_process(pid)
            })
          },
        )
      exited(ran:, status: 1, row:)
      event(scene:, words: "server ended (status 143)", row:)
      assert string.contains(
        soak.run_file(scene:, name: "server.log"),
        "serves the STS login",
      )
        as { row <> ": the server's log is kept" }
      assert soak.run_file(scene:, name: "erl_crash.dump") != ""
        as { row <> ": the crash dump is kept" }
      let started =
        result.unwrap(simplifile.read(scene.fakes <> "/server.env"), "")
      assert string.contains(
        started,
        "ERL_CRASH_DUMP=" <> soak.run_folder(scene) <> "/erl_crash.dump",
      )
        as {
          row
          <> ": the server's crash dump goes into the run folder; its environment is "
          <> started
        }
      every_process_ended(
        pids: support.blocked_pids(scene:, key: "bot.1"),
        row:,
      )
      let creates = soak.call_count(scene:, words: "createdb")
      let again = soak.run(scene:, extra: [])
      exited(ran: again, status: 0, row: row <> ", the run after it")
      says(scene:, words: "cooling down", row:)
      assert soak.call_count(scene:, words: "createdb") == creates
        as {
          row
          <> ": no run starts for an hour after a server that ended on its own"
        }
    }),
    Row("a bot ends early", fn(scene) {
      let row = "a bot ends early"
      soak.plant_serving_server(scene:)
      soak.plant_bot(scene:, number: 1, hold: False, status: 0)
      let ran =
        soak.run_until_stopped(
          scene:,
          extra: [#("GENESIS_SOAK_BOT_MINUTES", "30")],
          condition: fn() {
            string.contains(
              soak.run_file(scene:, name: "events.log"),
              "bot 1 ended early",
            )
          },
        )
      exited(ran:, status: 0, row:)
      event(scene:, words: "bot 1 ended early", row:)
    }),
    Row("a bot ends at its minutes and is restarted", fn(scene) {
      let row = "a bot ends at its minutes and is restarted"
      soak.plant_serving_server(scene:)
      soak.plant_bot(scene:, number: 1, hold: False, status: 0)
      let ran =
        soak.run_until_stopped(scene:, extra: [], condition: fn() {
          soak.call_count(scene:, words: "--prepared") >= 2
        })
      exited(ran:, status: 0, row:)
      assert soak.call_count(scene:, words: "--prepare ") == 1
        as { row <> ": the bot is prepared once, at the server's start" }
      assert !string.contains(
        soak.run_file(scene:, name: "events.log"),
        "ended early",
      )
        as { row <> ": a bot that ran its minutes is not early" }
    }),
  ])
}

/// The index of the first call with these words, in the order the calls were made.
fn position(
  calls calls: List(String),
  words words: String,
) -> Result(Int, Nil) {
  calls
  |> list.index_map(fn(call, index) { #(call, index) })
  |> list.find(fn(pair) { string.contains(pair.0, words) })
  |> result.map(fn(pair) { pair.1 })
}

/// Runs the launcher with a server that ends before its ready line, so the run ends right
/// after the copy and its migrations.
fn run_to_the_copy(
  scene scene: Scene,
  extra extra: List(#(String, String)),
) -> Ran {
  support.plant(
    scene:,
    key: "server",
    answer: Answer(exits: [1], output: "", error: ""),
  )
  soak.run(scene:, extra:)
}

pub fn the_soak_launcher_copies_the_database_only_from_the_host_scratch_source_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  each_row([
    Row(
      "the copy is createdb -T the source on the host Postgres, the old copy dropped first, the source's database settings go onto it, and the migrations run on the copy",
      fn(scene) {
        let row = "the copy"
        let ran = run_to_the_copy(scene:, extra: [])
        exited(ran:, status: 1, row:)
        let calls = support.calls(scene)
        let seen = " (the calls are " <> string.join(calls, " | ") <> ")"
        let assert Ok(drop) =
          position(
            calls:,
            words: "dropdb --if-exists -h 127.0.0.1 -p 5433 -U postgres gp_soak_run",
          )
          as { row <> ": the old copy is dropped" <> seen }
        let assert Ok(create) =
          position(
            calls:,
            words: "createdb -h 127.0.0.1 -p 5433 -U postgres -T scratch_source gp_soak_run",
          )
          as { row <> ": the copy is made from the named source" <> seen }
        let assert Ok(settings) =
          position(
            calls:,
            words: "psql -X -q -v ON_ERROR_STOP=1 -d postgres -f -",
          )
          as { row <> ": the source's settings go onto the copy" <> seen }
        let assert Ok(statements) =
          simplifile.read(scene.fakes <> "/psql.statements")
          as { row <> ": the statements the copy's psql was given" <> seen }
        assert statements
          == "alter database \"gp_soak_run\" set search_path=public, account, \"character\", content, migration;\n"
          as { row <> ": its search_path is set on the copy" <> seen }
        let assert Ok(migrate) = position(calls:, words: "migrate gp_soak_run")
          as { row <> ": the migrations run on the copy" <> seen }
        assert create < settings && settings < migrate
          as {
            row
            <> ": the settings go on after the copy is made and before it is migrated"
          }
        assert drop < create
          as { row <> ": the old copy goes before the new one is made" }
        assert create < migrate
          as { row <> ": the copy is migrated after it is made" }
        assert !update.called(scene:, text: "migrate scratch_source")
          as { row <> ": the source is never migrated" }
        assert soak.call_count(scene:, words: "createdb") == 1
          as { row <> ": one copy" }
      },
    ),
    Row(
      "the server runs against the Postgres the soak names, whatever env.sh exports",
      fn(scene) {
        let row = "the server's Postgres"
        soak.plant_bot(scene:, number: 1, hold: False, status: 0)
        soak.plant_env(
          scene:,
          text: soak.env_text(source: True, near: True)
            <> "export PGHOST=/tmp\nexport PGPORT=5433\nexport PGUSER=postgres\n",
        )
        let ran =
          run_to_the_copy(scene:, extra: [
            #("GENESIS_SOAK_PGHOST", "soak.example"),
            #("GENESIS_SOAK_PGPORT", "5555"),
            #("GENESIS_SOAK_PGUSER", "soaker"),
          ])
        exited(ran:, status: 1, row:)
        let started =
          result.unwrap(simplifile.read(scene.fakes <> "/server.env"), "")
        let lines = string.split(started, "\n")
        list.each(
          [
            "PGHOST=soak.example",
            "PGPORT=5555",
            "PGUSER=soaker",
            "PGDATABASE=gp_soak_run",
          ],
          fn(line) {
            assert list.contains(lines, line)
              as {
                row
                <> ": the server's environment holds "
                <> line
                <> "; it holds "
                <> string.join(lines, " ")
              }
          },
        )
      },
    ),
    Row("no source named in env.sh refuses", fn(scene) {
      let row = "no source named"
      soak.plant_env(scene:, text: soak.env_text(source: False, near: True))
      let ran = run_to_the_copy(scene:, extra: [])
      exited(ran:, status: 1, row:)
      says(scene:, words: "GENESIS_SOAK_SOURCE_DATABASE", row:)
      assert !update.called(scene:, text: "createdb")
        as { row <> ": nothing is copied" }
    }),
    Row("no near character named in env.sh refuses", fn(scene) {
      let row = "no near character named"
      soak.plant_env(scene:, text: soak.env_text(source: True, near: False))
      let ran = run_to_the_copy(scene:, extra: [])
      exited(ran:, status: 1, row:)
      says(scene:, words: "GENESIS_SOAK_NEAR", row:)
      assert !update.called(scene:, text: "createdb")
        as { row <> ": nothing is copied" }
    }),
    Row("the container's port 5434 refuses", fn(scene) {
      let row = "port 5434"
      let ran =
        run_to_the_copy(scene:, extra: [#("GENESIS_SOAK_PGPORT", "5434")])
      exited(ran:, status: 1, row:)
      says(scene:, words: "5434", row:)
      assert !update.called(scene:, text: "createdb")
        && !update.called(scene:, text: "dropdb")
        as {
          row <> ": the play Postgres is neither copied into nor dropped from"
        }
    }),
    Row("the play database genesis_play as the source refuses", fn(scene) {
      let row = "source genesis_play"
      soak.plant_env(
        scene:,
        text: "export GENESIS_SOAK_SOURCE_DATABASE=genesis_play\nexport GENESIS_SOAK_NEAR='Soak Near'\n",
      )
      let ran = run_to_the_copy(scene:, extra: [])
      exited(ran:, status: 1, row:)
      says(scene:, words: "genesis_play", row:)
      assert !update.called(scene:, text: "createdb")
        && !update.called(scene:, text: "dropdb")
        as { row <> ": the play database is neither copied nor dropped" }
    }),
  ])
}

pub fn the_soak_launcher_deletes_recordings_older_than_three_days_and_keeps_newer_ones_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- soak.with_soak_scene
  let runs = soak.soak_folder(scene) <> "/runs"
  let recordings = runs <> "/earlier/recordings"
  support.plant_home_file(
    scene:,
    name: "soak/runs/earlier/recordings/three-and-a-half-days/connection",
    text: "x\n",
  )
  support.plant_home_file(
    scene:,
    name: "soak/runs/earlier/recordings/two-and-a-half-days/connection",
    text: "x\n",
  )
  support.plant_home_file(
    scene:,
    name: "soak/runs/earlier/server.log",
    text: "a log\n",
  )
  support.plant_home_file(
    scene:,
    name: "soak/runs/fourteen-and-a-half-days/server.log",
    text: "an old log\n",
  )
  support.plant_home_file(
    scene:,
    name: "soak/runs/thirteen-and-a-half-days/server.log",
    text: "a log\n",
  )
  soak.make_hours_old(path: recordings <> "/three-and-a-half-days", hours: 84)
  soak.make_hours_old(path: recordings <> "/two-and-a-half-days", hours: 60)
  soak.make_hours_old(path: runs <> "/fourteen-and-a-half-days", hours: 348)
  soak.make_hours_old(path: runs <> "/thirteen-and-a-half-days", hours: 324)
  support.plant(
    scene:,
    key: support.connections,
    answer: Answer(
      exits: [0],
      output: "beam 1 TCP *:34000 (LISTEN)\n",
      error: "",
    ),
  )
  let ran = soak.run(scene:, extra: [])
  assert ran.status == 1 as { "the run ended at the held port; " <> ran.output }
  assert simplifile.is_directory(recordings <> "/three-and-a-half-days")
    == Ok(False)
    as "a recording folder 3.5 days old goes"
  assert simplifile.is_directory(recordings <> "/two-and-a-half-days")
    == Ok(True)
    as "a recording folder 2.5 days old stays"
  assert simplifile.is_file(runs <> "/earlier/server.log") == Ok(True)
    as "the run folder and its log stay"
  assert simplifile.is_directory(runs <> "/fourteen-and-a-half-days")
    == Ok(False)
    as "a run folder 14.5 days old goes with its log"
  assert simplifile.is_directory(runs <> "/thirteen-and-a-half-days")
    == Ok(True)
    as "a run folder 13.5 days old stays"
  Nil
}

/// The number of times the play service's `alert` ran, which with no Discord channel set
/// in env.sh (as in a scene) logs "no alert sent".
fn alerts(scene: Scene) -> Int {
  list.length(string.split(soak.log_of(scene), "no alert sent")) - 1
}

pub fn the_soak_launcher_alerts_a_lasting_failure_once_until_it_clears_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- soak.with_soak_scene
  let broken = Answer(exits: [1], output: "", error: "error: unknown type\n")
  support.plant(scene:, key: "build", answer: broken)
  let first = soak.run(scene:, extra: [])
  exited(ran: first, status: 1, row: "the build fails")
  assert alerts(scene) == 1
    as {
      "the first failure is alerted once; the log is " <> soak.log_of(scene)
    }
  let second = soak.run(scene:, extra: [])
  exited(ran: second, status: 1, row: "the build fails again")
  assert alerts(scene) == 1
    as {
      "the same failure at the next start is not alerted again; the log is "
      <> soak.log_of(scene)
    }
  support.plant(scene:, key: "build", answer: support.quiet)
  soak.plant_bot(scene:, number: 1, hold: False, status: 0)
  let past = run_to_the_copy(scene:, extra: [])
  exited(ran: past, status: 1, row: "the run gets past the build")
  let assert Ok(Nil) = simplifile.delete(soak.soak_folder(scene) <> "/cooldown")
  support.plant(scene:, key: "build", answer: broken)
  let again = soak.run(scene:, extra: [])
  exited(ran: again, status: 1, row: "the build fails after it had cleared")
  assert alerts(scene) == 2
    as {
      "a failure that came back after a run got past its step is alerted again; the log is "
      <> soak.log_of(scene)
    }
  Nil
}

pub fn the_soak_launcher_refuses_to_start_when_a_tool_it_calls_is_not_on_the_path_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- soak.with_soak_scene
  let assert Ok(Nil) = simplifile.delete(scene.fakes <> "/erl")
  let ran = soak.run(scene:, extra: [])
  exited(ran:, status: 1, row: "erl is not on the path")
  says(scene:, words: "erl is not on the PATH", row: "erl is not on the path")
  assert !update.called(scene:, text: "createdb")
    as "nothing is copied by a launcher that cannot start the server"
  Nil
}

/// The bot counts a run may use for these rows: bots 1 to 20.
const most_bots = 20

/// What the `character` table says of each of these names inserted for one account, in order:
/// the constraint that refused it, or "accepted". The table is the one copy of the client's name
/// rule (migration 0014, `character_name_follows_rule_0`) and of the unique name
/// (`character_name_unique`), so a name it accepts is one a bot's `--prepare` can seat.
fn the_table_says_of(names names: List(String)) -> List(String) {
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let said =
    list.map(names, fn(name) {
      case
        character_support.try_insert(
          pool: store.pool,
          account:,
          name:,
          class_id: 1,
          path: 0,
        )
      {
        Ok(_) -> "accepted"
        Error(character_support.Refused(constraint:)) -> constraint
        Error(character_support.NotAConstraint) ->
          "a failure that is no constraint"
      }
    })
  account_store_support.stop(store)
  said
}

pub fn the_names_the_launcher_gives_its_bots_follow_the_character_name_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- soak.with_soak_scene
  let ran = soak.run_bots(scene:, count: most_bots)
  exited(ran:, status: 0, row: "twenty bots run")
  let names =
    list.flat_map(
      number_support.counting(from: 1, count: most_bots),
      fn(number) {
        list.append(
          soak.bot_names(scene:, kind: "prepare", number:),
          soak.bot_names(scene:, kind: "bot", number:),
        )
      },
    )
  assert list.length(names) == 2 * most_bots
    as {
      "each of 20 bots gave one --prepare name and one --prepared name; the names are "
      <> string.join(names, " | ")
    }
  let prepared =
    list.flat_map(
      number_support.counting(from: 1, count: most_bots),
      fn(number) { soak.bot_names(scene:, kind: "prepare", number:) },
    )
  assert list.length(list.unique(list.map(prepared, string.lowercase)))
    == most_bots
    as {
      "no two bots share a name, case folded; the names are "
      <> string.join(prepared, " | ")
    }
  let said = the_table_says_of(names: prepared)
  assert said == list.repeat("accepted", most_bots)
    as {
      "the character table accepts every bot's name (the client's rule 0 and a unique name); it said "
      <> string.join(
        list.map2(prepared, said, fn(n, s) { n <> ": " <> s }),
        " | ",
      )
    }
  Nil
}

pub fn both_calls_of_one_bot_use_the_same_name_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use scene <- soak.with_soak_scene
  let ran = soak.run_bots(scene:, count: 3)
  exited(ran:, status: 0, row: "three bots run")
  let pairs =
    list.map(number_support.counting(from: 1, count: 3), fn(number) {
      #(
        soak.bot_names(scene:, kind: "prepare", number:),
        soak.bot_names(scene:, kind: "bot", number:),
      )
    })
  // The `--prepare` call writes the account and the character under its name, so a row of that
  // name is what the table must take, and the `--prepared` call finds it by the same name.
  let said = the_table_says_of(names: list.flat_map(pairs, fn(pair) { pair.0 }))
  assert said == list.repeat("accepted", 3)
    as {
      "the character each --prepare seats is accepted by the table; it said "
      <> string.join(said, " | ")
    }
  list.each(pairs, fn(pair) {
    let #(prepare, prepared) = pair
    assert list.length(prepare) == 1 && prepare == prepared
      as {
        "a bot's --prepare and --prepared calls carry one --as value; they carry "
        <> string.join(prepare, "|")
        <> " and "
        <> string.join(prepared, "|")
      }
  })
  Nil
}

pub fn a_marker_file_with_no_status_written_yet_is_not_the_end_of_the_run_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  // The launcher's process creates `ended` and only then writes the status into it
  // (`simplifile.write`), so a reader between the two finds the file empty.
  assert simplifile.write(folder <> "/ended", "") == Ok(Nil)
    as "the empty marker was planted"
  assert !soak.has_ended(folder)
    as "an empty ended file is not the end of the run"
  assert soak.ended_status(folder) == Error(Nil)
    as "an empty ended file holds no status"
  assert simplifile.write(folder <> "/ended", "12") == Ok(Nil)
    as "the status was written"
  assert soak.has_ended(folder) as "a file holding 12 is the end of the run"
  assert soak.ended_status(folder) == Ok(12) as "the status read is 12"
  Nil
}
