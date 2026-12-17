//// The soak bot's tool (`bots/soak_bot`): the arguments it reads, the rows it plays one at a
//// time, and what each row writes, with the socket tests of its entry. Expected values come
//// from these places.
//// - The tool's own interface: `--run DIR --ports STS,AUTH,GAME --limit-minutes N
////   [--row KEY]...`, and a line for each row when it ends. The limit is 30 minutes when none
////   is given, a marked guess.
//// - The words for an unknown key are `row_account.describe`'s, the account tool's own.
//// - The twelve rows and their keys: `bot_measure.rows` over the fixture's `CharacterCreation`
////   rows, whose keys the committed baseline `test/fixture/bot_measure/baseline.tsv` holds.
//// - A row's account is `row_account.login_name` and `row_account.password`, as
////   `row_account.prepare` makes it.
//// - The character's class and faction: the CharacterCreation row's (`classId`, `factionId`);
////   a Medic is class 4, the Exile faction 167 and the Dominion 166.
//// - A failed connect is `socket_failure.ConnectFailed`, raised by `login_client.connect`
////   with the reason `mug.describe_error(mug.Econnrefused)` (`socket_failure_test`).
//// No test here runs a real clock: the hooks are injected, as in `row_run_test`.

import bots/bot_measure.{type Row, Row}
import bots/game_client
import bots/login_client.{Ports}
import bots/row_account.{UnknownKey}
import bots/row_data.{NoStartPlace, Setup}
import bots/row_rule
import bots/row_run.{NotWritten, Wrote}
import bots/soak_bot.{type Live, Live, Mode, Refused, Shell}
import bots/socket_failure.{ConnectFailed}
import bots/socket_read
import exception
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dict
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import load/load_player
import mug
import pog
import simplifile
import support/already_there
import support/driven_time
import support/fixture_tables
import support/game_wire_support
import support/login_support
import support/quest_plan_support
import support/recording_support
import support/row_support
import support/tutorial_bot_support
import tools/dashboard_support
import tools/owned_test

/// The planted world the bot measure runs on, which the entry of the tutorial needs.
const world_folder = "test/fixture/world_data_bot_measure"

/// The row limit when `--limit-minutes` is not given: 30 minutes.
const default_limit_ms = 1_800_000

fn fixture_rows() -> List(Row) {
  bot_measure.rows(creations: creation_table.all(fixture_tables.shared()))
}

fn row_named(key key: String) -> Row {
  let assert Ok(row) = list.find(fixture_rows(), fn(row) { row.key == key })
    as "the fixture holds a row of this key"
  row
}

/// The Exile Medic, CharacterCreation 477 in the fixture.
fn medic_exile() -> Row {
  Row(
    key: "Medic Exile",
    creation_id: 477,
    class_id: 4,
    faction_id: bot_measure.exile_faction,
  )
}

/// The hooks of a bot whose clock never moves and whose server never writes: no test here
/// runs a real clock.
fn no_clock() -> Live {
  Live(
    poll: fn(_game, have, _wait) { Ok(#([], have)) },
    sleep: fn(_ms) { Nil },
    now: fn() { 0 },
    silence_wait_ms: 10_000,
  )
}

fn a_setup() -> row_data.Setup {
  Setup(
    start_zone: tutorial_bot_support.start_zone(),
    sources: quest_plan_support.sources(),
    spawns: set.new(),
    places: dict.new(),
  )
}

/// What a row's file reports, as the tool's line says it: for a row that wrote.
fn wrote(row row: Row, frames_heard frames_heard: Int) -> row_run.Outcome {
  Wrote(
    path: "d/rows/" <> row.key <> ".tsv",
    measured: row_support.measured_whole(
      row:,
      frames: row_support.route_frames(faction_id: row.faction_id),
      stopped: None,
      aside: [],
    ),
    frames_heard:,
  )
}

pub fn the_tools_arguments_are_read_into_one_mode_or_refused_with_their_words_test() -> Nil {
  use <- owned_test.run(30_000)
  let run = ["--run", "soak"]
  let ports = ["--ports", "16700,33215,34100"]
  let base =
    Mode(
      dir: "soak",
      ports: Ports(sts_port: 16_700, auth_port: 33_215, game_port: 34_100),
      limit_ms: default_limit_ms,
      keys: [],
    )
  assert soak_bot.parse(arguments: list.append(run, ports)) == Ok(base)
    as "the limit is 30 minutes and no key means all rows, once the rows are known"
  assert soak_bot.parse(
      arguments: list.flatten([
        ports,
        ["--row", "Warrior Exile", "--limit-minutes", "15"],
        run,
        ["--row", "Medic Dominion"],
      ]),
    )
    == Ok(
      Mode(..base, limit_ms: 900_000, keys: ["Warrior Exile", "Medic Dominion"]),
    )
    as "the flags come in any order; the keys keep the order given; minutes are 60000 ms each"
  assert soak_bot.parse(
      arguments: list.flatten([
        run,
        ports,
        ["--limit-minutes", "1"],
      ]),
    )
    == Ok(Mode(..base, limit_ms: 60_000))
    as "one minute"

  // Each refusal says which flag, or which word, it refused.
  let refused = [
    #(
      list.append(run, ["--ports", "1,2,3", "--limit-minutes", "0"]),
      "--limit-minutes",
    ),
    #(
      list.append(run, ["--ports", "1,2,3", "--limit-minutes", "-1"]),
      "--limit-minutes",
    ),
    #(
      list.append(run, ["--ports", "1,2,3", "--limit-minutes", "1.5"]),
      "--limit-minutes",
    ),
    #(
      list.append(run, ["--ports", "1,2,3", "--limit-minutes", "soon"]),
      "--limit-minutes",
    ),
    #(list.append(run, ["--ports", "1,2"]), "--ports"),
    #(list.append(run, ["--ports", "1,2,3,4"]), "--ports"),
    #(list.append(run, ["--ports", "0,2,3"]), "--ports"),
    #(list.append(run, ["--ports", "1,2,65536"]), "--ports"),
    #(list.append(run, ["--ports", "a,b,c"]), "--ports"),
    #(ports, "--run"),
    #(run, "--ports"),
    #(list.flatten([run, run, ports]), "--run"),
    #(list.flatten([run, ports, ports]), "--ports"),
    #(
      list.flatten([
        run,
        ports,
        ["--limit-minutes", "1", "--limit-minutes", "2"],
      ]),
      "--limit-minutes",
    ),
    #(list.flatten([run, ports, ["--wat"]]), "--wat"),
    #(list.flatten([run, ports, ["--prepare"]]), "--prepare"),
    #(["--run"], "--run"),
    #(list.flatten([run, ports, ["--row"]]), "--row"),
    #(list.flatten([run, ports, ["--limit-minutes"]]), "--limit-minutes"),
  ]
  list.each(refused, fn(case_) {
    let #(arguments, named) = case_
    case soak_bot.parse(arguments:) {
      Ok(_) -> panic as { string.join(arguments, " ") <> " was read as a mode" }
      Error(Refused(words:)) -> {
        assert string.contains(words, named)
          as {
            string.inspect(arguments)
            <> " is refused in words that name "
            <> named
            <> ": "
            <> words
          }
        Nil
      }
    }
  })

  // No `--row` names every row of the table, in its order.
  let rows = fixture_rows()
  assert list.length(rows) == 12 as "the fixture holds the twelve rows"
  assert soak_bot.rows_for(rows:, keys: []) == Ok(rows)
    as "no --row: all rows of bot_measure.rows, in order"
  assert soak_bot.rows_for(rows:, keys: ["Medic Dominion", "Warrior Exile"])
    == Ok([row_named("Warrior Exile"), row_named("Medic Dominion")])
    as "the rows named, in the table's order"
}

pub fn an_unknown_row_key_is_refused_with_the_listed_keys_before_a_socket_opens_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows = fixture_rows()
  let known = list.map(rows, fn(row) { row.key })
  assert list.length(known) == 12 as "the twelve keys are listed"
  let expected = fn(key) { row_account.describe(UnknownKey(key:, known:)) }
  assert soak_bot.rows_for(rows:, keys: ["Warrior Wrong"])
    == Error(Refused(expected("Warrior Wrong")))
    as "the words are the account tool's for the same key, with every key listed"
  assert soak_bot.rows_for(rows:, keys: ["Warrior Exile", "Medic Wrong"])
    == Error(Refused(expected("Medic Wrong")))
    as "one unknown key among known ones refuses the whole request"
  assert string.contains(expected("x"), "Warrior Exile")
    && string.contains(expected("x"), "Medic Dominion")
    as "the keys are in the words"
}

/// What the loop's outside did, in order: a subject the fakes send to and the test reads.
fn recorded(events events: process.Subject(String)) -> List(String) {
  case
    already_there.look(
      from: events,
      because: "the fakes ran in this process and sent each event before the loop returned",
    )
  {
    Ok(event) -> [event, ..recorded(events:)]
    Error(Nil) -> []
  }
}

pub fn every_rows_setup_is_made_before_the_first_socket_and_a_row_starts_after_the_one_before_ended_test() -> Nil {
  use <- owned_test.run(30_000)
  let first = row_named("Warrior Exile")
  let second = row_named("Medic Dominion")
  let events = process.new_subject()
  let note = fn(text) { process.send(events, text) }
  let shell = fn(setup: fn(Row) -> Result(row_data.Setup, row_data.Missing)) {
    Shell(
      setup:,
      run_row: fn(row, _setup) {
        note("start " <> row.key)
        note("end " <> row.key)
        wrote(row:, frames_heard: 7)
      },
      say: fn(line) { note("line " <> line) },
    )
  }

  // Two rows: every setup first, then each row whole, its line printed before the next starts.
  let ended =
    soak_bot.play_rows(
      rows: [first, second],
      shell: shell(fn(row) {
        note("setup " <> row.key)
        Ok(a_setup())
      }),
    )
  assert ended == Ok(0) as "two rows that wrote end with status 0"
  assert recorded(events:)
    == [
      "setup Warrior Exile",
      "setup Medic Dominion",
      "start Warrior Exile",
      "end Warrior Exile",
      "line Warrior Exile: wrote d/rows/Warrior Exile.tsv, 7 frames heard",
      "start Medic Dominion",
      "end Medic Dominion",
      "line Medic Dominion: wrote d/rows/Medic Dominion.tsv, 7 frames heard",
    ]
    as "all setups before any row starts; a row's line before the next row starts"

  // A setup that raises: nothing starts, nothing is printed, and the crash is not caught.
  let crashed =
    exception.rescue(fn() {
      soak_bot.play_rows(
        rows: [first, second],
        shell: shell(fn(row) {
          note("setup " <> row.key)
          case row == second {
            True -> panic as "a world no content load holds"
            False -> Ok(a_setup())
          }
        }),
      )
    })
  assert case crashed {
    Error(exception.Errored(_)) -> True
    _ -> False
  }
    as "a setup that raises ends the tool by its crash"
  assert recorded(events:) == ["setup Warrior Exile", "setup Medic Dominion"]
    as "no row started and no line was printed after the crash"

  // A row whose data is missing: the tool ends before any socket, in the words of the row's
  // gap, and writes nothing.
  let missing = NoStartPlace(creation_id: second.creation_id)
  let refused =
    soak_bot.play_rows(
      rows: [first, second],
      shell: shell(fn(row) {
        note("setup " <> row.key)
        case row == second {
          True -> Error(missing)
          False -> Ok(a_setup())
        }
      }),
    )
  assert refused
    == Error(Refused(
      "Medic Dominion: "
      <> row_data.describe_missing(missing:)
      <> ": no row was played",
    ))
    as "the tool ends with the row's key and the words of what its tables lack"
  assert recorded(events:) == ["setup Warrior Exile", "setup Medic Dominion"]
    as "no row started"
}

pub fn a_row_with_no_file_does_not_stop_the_rest_and_sets_the_status_at_the_end_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows = [
    row_named("Warrior Exile"),
    row_named("Medic Dominion"),
    row_named("Medic Exile"),
  ]
  let events = process.new_subject()
  let shell = fn(outcome: fn(Row) -> row_run.Outcome) {
    Shell(
      setup: fn(_) { Ok(a_setup()) },
      run_row: fn(row, _setup) {
        process.send(events, "start " <> row.key)
        outcome(row)
      },
      say: fn(line) { process.send(events, "line " <> line) },
    )
  }

  let ended =
    soak_bot.play_rows(
      rows:,
      shell: shell(fn(row) {
        case row.key {
          "Medic Dominion" ->
            NotWritten(words: "stuck at the second quest: no way on")
          _ -> wrote(row:, frames_heard: 12)
        }
      }),
    )
  assert ended == Ok(1)
    as "a row that wrote nothing makes the status 1 at the end"
  assert recorded(events:)
    == [
      "start Warrior Exile",
      "line Warrior Exile: wrote d/rows/Warrior Exile.tsv, 12 frames heard",
      "start Medic Dominion",
      "line Medic Dominion: no file: stuck at the second quest: no way on",
      "start Medic Exile",
      "line Medic Exile: wrote d/rows/Medic Exile.tsv, 12 frames heard",
    ]
    as "the row after the one with no file still plays, and each row has one line"

  let all_wrote =
    soak_bot.play_rows(
      rows:,
      shell: shell(fn(row) { wrote(row:, frames_heard: 3) }),
    )
  assert all_wrote == Ok(0) as "every row wrote: status 0"
  assert list.length(recorded(events:)) == 6
    as "one start and one line for each of the three rows"

  let none =
    soak_bot.play_rows(
      rows: [],
      shell: shell(fn(row) { wrote(row:, frames_heard: 3) }),
    )
  assert none == Ok(0) as "no row to play is no failure"
}

pub fn each_frame_is_told_exactly_once_and_the_heard_count_equals_frames_read_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let row = medic_exile()
    // An entry with no 0x636 grant: play ends Stuck at "enter the simulation", with no read
    // of the socket, and its report goes through `row_rule.counted`.
    let entry =
      list.filter(
        tutorial_bot_support.entry_with(quest_id: 10_513, bag: []),
        fn(frame: Frame) { frame.message_id != 0x0636 },
      )
    assert list.length(entry) > 3 as "the entry holds frames to count"
    let outcome =
      row_run.run(
        row:,
        stood_in: fn(_) { False },
        limit_ms: 600_000,
        dir: folder,
        work: soak_bot.work(
          row:,
          setup: a_setup(),
          fight_rows: tutorial_bot_support.fight_rows(),
          enter: fn() {
            // The game is made in the worker: its kept bytes are read by that process only.
            #(
              tutorial_bot_support.peer_game(limit: socket_read.Open),
              entry,
              <<>>,
            )
          },
          live: no_clock(),
        ),
        hooks: row_support.waiting_hooks(first: fn() { Nil }),
      )
    let assert Wrote(path:, measured: _, frames_heard:) = outcome
      as {
        "a play that is stuck and heard every frame once is written, not NoFile: "
        <> string.inspect(outcome)
      }
    assert frames_heard == list.length(entry)
      as "the entry's frames were told once each: the count of the collector equals the frames read"
    let assert Ok(text) = simplifile.read(path) as "the row's file is read"
    assert string.contains(text, "stuck at enter the simulation")
      as "the play ended stuck where the entry gave no grant"
  })
}

pub fn a_closed_port_ends_the_row_with_the_connect_failure_words_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let row = medic_exile()
    let port = dashboard_support.free_port()
    let ports = Ports(sts_port: port, auth_port: port, game_port: port)
    let ended =
      soak_bot.play_rows(
        rows: [row],
        shell: Shell(
          setup: fn(_) { Ok(a_setup()) },
          run_row: fn(row, setup) {
            row_run.run(
              row:,
              stood_in: fn(_) { False },
              limit_ms: 600_000,
              dir: folder,
              work: soak_bot.work(
                row:,
                setup:,
                fight_rows: tutorial_bot_support.fight_rows(),
                enter: fn() { soak_bot.enter(row:, ports:) },
                live: no_clock(),
              ),
              hooks: row_support.waiting_hooks(first: fn() { Nil }),
            )
          },
          say: fn(_line) { Nil },
        ),
      )
    assert ended == Ok(0)
      as "a row that wrote a file, whatever its ending, is status 0"
    let words =
      row_rule.describe_failure(ConnectFailed(
        port:,
        reason: mug.describe_error(mug.Econnrefused),
      ))
    let expected =
      row_support.measured_whole(
        row:,
        frames: [],
        stopped: Some(words),
        aside: [],
      )
    let assert Ok(line) = bot_measure.baseline_line(measured: expected)
    assert simplifile.read(folder <> "/rows/Medic Exile.tsv")
      == Ok(line <> "\n")
      as "the file's words are the connect failure's"
  })
}

/// The characters the account of the login name holds: name, class and faction.
fn characters_of(
  pool pool: pog.Connection,
  login_name login_name: String,
) -> List(#(String, Int, Int)) {
  let assert Ok(returned) =
    pog.query(
      "select c.name, c.class_id::int, c.faction_id from character c join account a on a.account_id = c.account_id where a.login_name = $1 order by c.character_id",
    )
    |> pog.parameter(pog.text(login_name))
    |> pog.returning({
      use name <- decode.field(0, decode.string)
      use class_id <- decode.field(1, decode.int)
      use faction_id <- decode.field(2, decode.int)
      decode.success(#(name, class_id, faction_id))
    })
    |> pog.execute(pool)
    as "the characters are read"
  returned.rows
}

pub fn the_tool_enters_the_world_as_the_row_through_a_real_login_and_refuses_an_account_that_holds_a_character_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- game_wire_support.on_rows_with_turrets_that_never_deflect()
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: world_folder,
      tables:,
      time:,
      tutorial: True,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let ports = login_support.ports(started)
  let exile = row_named("Medic Exile")
  let dominion = row_named("Medic Dominion")
  let held = row_named("Warrior Dominion")
  let assert Ok(_) = row_account.prepare(pool:, rows: [exile, dominion, held])
    as "the three rows' accounts are made"

  // Two rows enter through the real login: the character is the row's, in the world.
  list.each([exile, dominion], fn(row) {
    let #(game, entry, _have) = soak_bot.enter(row:, ports:)
    assert characters_of(pool:, login_name: row_account.login_name(row:))
      == [#(row.key, row.class_id, row.faction_id)]
      as { row.key <> ": the character is the row's class and faction" }
    let ids = list.map(entry, fn(frame: Frame) { frame.message_id })
    assert list.contains(ids, 0x01BC) && list.contains(ids, 0x035C)
      as { row.key <> ": the entry holds 0x01BC and 0x035C" }
    game_client.close(game:)
  })

  // An account that already holds a character: the row writes no file and the words name it.
  let account =
    load_player.Account(
      login_name: row_account.login_name(row: held),
      password: row_account.password,
      seed: 1,
      character_name: "Held Already",
    )
  let #(game, _auth) = load_player.log_in(account:, ports:)
  let _id =
    load_player.create_character(
      game:,
      name: account.character_name,
      creation_id: held.creation_id,
      labels: row_data.labels(row: held),
    )
  assert list.length(load_player.characters(game)) == 1
    as "the characters of the account are read from the list"
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let lines = process.new_subject()
  let ended =
    recording_support.in_folder(fn(folder) {
      let ended =
        soak_bot.play_rows(
          rows: [held],
          shell: Shell(
            setup: fn(_) { Ok(a_setup()) },
            run_row: fn(row, setup) {
              row_run.run(
                row:,
                stood_in: fn(_) { False },
                limit_ms: 600_000,
                dir: folder,
                work: soak_bot.work(
                  row:,
                  setup:,
                  fight_rows: tutorial_bot_support.fight_rows(),
                  enter: fn() { soak_bot.enter(row:, ports:) },
                  live: no_clock(),
                ),
                hooks: row_support.waiting_hooks(first: fn() { Nil }),
              )
            },
            say: fn(line) { process.send(lines, line) },
          ),
        )
      assert simplifile.read(folder <> "/rows/" <> held.key <> ".tsv")
        == Error(simplifile.Enoent)
        as "a row whose account holds a character writes no file"
      ended
    })
  assert ended == Ok(1) as "the row wrote nothing: status 1"
  let line =
    already_there.message(
      from: lines,
      because: "the row's line was said in this process before play_rows returned",
    )
  assert string.starts_with(line, held.key <> ": no file: ")
    && string.contains(line, row_account.login_name(row: held))
    && string.contains(line, account.character_name)
    as { "the words name the account and its character: " <> line }
  assert characters_of(pool:, login_name: account.login_name)
    == [#(account.character_name, held.class_id, held.faction_id)]
    as "the tool made no second character"
  login_support.stop(started)
}
