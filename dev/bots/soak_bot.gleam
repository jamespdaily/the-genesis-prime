//// The soak bot's tool: plays class-and-faction rows on a running server, one at a time, each
//// on a real socket and the real clock, and writes each row's result file.
////
//// ```
//// arguments ─► parse ─► Mode ─► rows_for(table rows, keys) ─► the rows
////                                      │
////          row_data.setup of EVERY row (before any socket; a lack ends the tool)
////                                      │
////   for each row, in order:  row_run.run ──► Wrote(path, measured, frames_heard) | NotWritten
////        worker: enter (log in, make the row's character, play into the world)
////                 └─► tutorial_bot.play over the real socket (it tells the collector itself)
////                                      │
////   one line per row ─► the status: 1 when a row wrote nothing, else 0
//// ```
////
//// The tool tells the collector nothing itself: `tutorial_bot.play` tells the entry frames and
//// the frames of every read, so a second tell would count a frame twice and `row_run`'s count
//// guard would refuse every row. A row's account is the one `bots/row_account --prepare` made
//// (`row_account.login_name`); an account that already holds a character is refused, as a
//// replay on another character would measure another start.

import argv
import bots/bot_measure.{type Row}
import bots/fight_plan
import bots/game_client.{type Game, Game}
import bots/login_client.{type Ports}
import bots/quest_plan
import bots/row_account
import bots/row_data
import bots/row_env
import bots/row_run
import bots/socket_read
import bots/tutorial_bot
import genesis_prime
import genesis_prime/data/message/character_list_entry.{type CharacterListEntry}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import load/load_player.{Account}
import tools/dev_database
import tools/dev_exit
import tools/table_folder

/// What the arguments ask for: the folder that holds the `rows` folder of the result files, the
/// three ports of the running server, the time limit of each row in milliseconds, and the row
/// keys (none: every row).
pub type Mode {
  Mode(dir: String, ports: Ports, limit_ms: Int, keys: List(String))
}

/// Why the tool does not run, in words.
pub type Refused {
  Refused(words: String)
}

/// The time limit of a row when `--limit-minutes` is not given, in minutes. A guess, marked: the
/// tutorial route's play on a real clock has no measured length yet, and the limit only cuts a
/// row that no longer makes progress.
const default_limit_minutes = 30

const usage =
  "usage: gleam run -m bots/soak_bot -- --run DIR --ports STS,AUTH,GAME [--limit-minutes N] [--row \"<key>\"]..."

/// What `parse` has read so far.
type Raw {
  Raw(
    dir: Option(String),
    ports: Option(Ports),
    minutes: Option(Int),
    keys: List(String),
  )
}

/// The mode the arguments ask for, or the words for the first flag that is wrong.
pub fn parse(arguments arguments: List(String)) -> Result(Mode, Refused) {
  use raw <- result.try(read(
    arguments:,
    raw: Raw(dir: None, ports: None, minutes: None, keys: []),
  ))
  case raw.dir, raw.ports {
    Some(dir), Some(ports) ->
      Ok(Mode(
        dir:,
        ports:,
        limit_ms: option.unwrap(raw.minutes, default_limit_minutes) * 60_000,
        keys: list.reverse(raw.keys),
      ))
    None, _ -> Error(Refused("--run is missing. " <> usage))
    _, None -> Error(Refused("--ports is missing. " <> usage))
  }
}

fn read(
  arguments arguments: List(String),
  raw raw: Raw,
) -> Result(Raw, Refused) {
  case arguments {
    [] -> Ok(raw)
    ["--run", dir, ..rest] if dir != "" ->
      case raw.dir {
        Some(_) -> Error(twice("--run"))
        None -> read(arguments: rest, raw: Raw(..raw, dir: Some(dir)))
      }
    ["--ports", text, ..rest] ->
      case raw.ports, login_client.read_ports(text) {
        Some(_), _ -> Error(twice("--ports"))
        None, Ok(ports) ->
          read(arguments: rest, raw: Raw(..raw, ports: Some(ports)))
        None, Error(Nil) ->
          Error(Refused(
            "--ports takes the STS, auth and game ports, each from 1 to 65535, as in 16700,33215,34100; it was \""
            <> text
            <> "\"",
          ))
      }
    ["--limit-minutes", text, ..rest] ->
      case raw.minutes, int.parse(text) {
        Some(_), _ -> Error(twice("--limit-minutes"))
        None, Ok(minutes) if minutes > 0 ->
          read(arguments: rest, raw: Raw(..raw, minutes: Some(minutes)))
        None, _ ->
          Error(Refused(
            "--limit-minutes takes a whole number of minutes above 0; it was \""
            <> text
            <> "\"",
          ))
      }
    ["--row", key, ..rest] if key != "" ->
      read(arguments: rest, raw: Raw(..raw, keys: [key, ..raw.keys]))
    [flag, ..]
      if flag == "--run"
      || flag == "--ports"
      || flag == "--row"
      || flag == "--limit-minutes"
    -> Error(Refused(flag <> " takes a value. " <> usage))
    [word, ..] ->
      Error(Refused("the argument \"" <> word <> "\" is not known. " <> usage))
  }
}

fn twice(flag: String) -> Refused {
  Refused(flag <> " is given twice. " <> usage)
}

/// The rows the keys name, once each and in the table's order: every row for no key. A key no
/// row has refuses the whole request, in the words that list every key.
pub fn rows_for(
  rows rows: List(Row),
  keys keys: List(String),
) -> Result(List(Row), Refused) {
  row_account.choose(rows:, keys:)
  |> result.map_error(fn(failure) { Refused(row_account.describe(failure)) })
}

/// What the tool's loop needs from outside: the setup of a row from the tables, the play of a
/// row (`row_run.run`), and where a line is said.
pub type Shell {
  Shell(
    setup: fn(Row) -> Result(row_data.Setup, row_data.Missing),
    run_row: fn(Row, row_data.Setup) -> row_run.Outcome,
    say: fn(String) -> Nil,
  )
}

/// Makes the setup of every row first, so a row the tables lack ends the tool before any socket
/// opens; then plays the rows one after the other and says one line for each. Gives the
/// status: 1 when any row wrote nothing, else 0.
pub fn play_rows(
  rows rows: List(Row),
  shell shell: Shell,
) -> Result(Int, Refused) {
  use setups <- result.try(
    list.try_map(rows, fn(row) {
      shell.setup(row)
      |> result.map(fn(setup) { #(row, setup) })
      |> result.map_error(fn(missing) {
        Refused(
          row.key
          <> ": "
          <> row_data.describe_missing(missing:)
          <> ": no row was played",
        )
      })
    }),
  )
  let outcomes =
    list.map(setups, fn(played) {
      let #(row, setup) = played
      let outcome = shell.run_row(row, setup)
      shell.say(line(row:, outcome:))
      outcome
    })
  Ok(
    case
      list.any(outcomes, fn(outcome) {
        case outcome {
          row_run.NotWritten(..) -> True
          row_run.Wrote(..) -> False
        }
      })
    {
      True -> 1
      False -> 0
    },
  )
}

/// The line the tool says for a row: where its file is and how many frames the collector heard,
/// or why it wrote none.
fn line(row row: Row, outcome outcome: row_run.Outcome) -> String {
  case outcome {
    row_run.Wrote(path:, frames_heard:, ..) ->
      row.key
      <> ": wrote "
      <> path
      <> ", "
      <> int.to_string(frames_heard)
      <> " frames heard"
    row_run.NotWritten(words:) -> row.key <> ": no file: " <> words
  }
}

/// The real clock's hooks of a row: the timed read of the game socket, the sleep, the
/// monotonic clock in milliseconds, and how long an absence stays pending.
pub type Live {
  Live(
    poll: row_env.Poll,
    sleep: fn(Int) -> Nil,
    now: fn() -> Int,
    silence_wait_ms: Int,
  )
}

/// A row's work: enters the world as the row, then plays the tutorial route to its end over the
/// socket. The reads before the entry keep the login's limit; those after it wait as long as
/// `live`'s polls say (`socket_read.Open`). It tells the collector nothing itself:
/// `tutorial_bot.play` tells the entry's frames and every read's.
pub fn work(
  row row: Row,
  setup setup: row_data.Setup,
  fight_rows fight_rows: fight_plan.Rows,
  enter enter: fn() -> #(Game, List(Frame), BitArray),
  live live: Live,
) -> row_run.Work {
  fn(tell) {
    let #(game, entry, have) = enter()
    tutorial_bot.play(
      game: Game(..game, limit: socket_read.Open),
      have:,
      entry:,
      env: row_env.env(
        poll: live.poll,
        sleep: live.sleep,
        now: live.now,
        silence_wait_ms: live.silence_wait_ms,
        rows: fight_rows,
        sources: setup.sources,
        spawns: Some(setup.spawns),
        places: setup.places,
        heard: tell,
      ),
      route_start: bot_measure.route_of(row.faction_id).first_quest,
      start_zone: setup.start_zone,
      until: fn(_) { False },
    )
  }
}

/// The character name of a row: its key, which is letters and the one space the client's name
/// rule 0 requires. A guess, marked: any name that rule holds does, as the row is told by its
/// account.
fn character_name(row row: Row) -> String {
  row.key
}

/// Logs in as the row's account, makes the row's character and plays it into the world: the
/// game connection, the entry's frames and the bytes the entry's read kept. An account that
/// already holds a character ends the worker, with words that name the account and the
/// character.
pub fn enter(
  row row: Row,
  ports ports: Ports,
) -> #(Game, List(Frame), BitArray) {
  let login_name = row_account.login_name(row:)
  let #(game, _auth) =
    load_player.log_in(
      account: Account(
        login_name:,
        password: row_account.password,
        seed: 1,
        character_name: character_name(row:),
      ),
      ports:,
    )
  case load_player.characters(game) {
    [] -> Nil
    held ->
      panic as {
        "the account "
        <> login_name
        <> " already holds a character: "
        <> string.join(list.map(held, named), ", ")
        <> "; a replay on another character would measure another start"
      }
  }
  let character_id =
    load_player.create_character(
      game:,
      name: character_name(row:),
      creation_id: row.creation_id,
      labels: row_data.labels(row:),
    )
  let #(entry, have) = load_player.play_into_world(game:, character_id:)
  #(game, entry, have)
}

fn named(entry: CharacterListEntry) -> String {
  "\"" <> entry.name <> "\""
}

/// How long the real clock's reads stay silent before an absence is taken as present, in
/// milliseconds. A guess, marked.
const silence_wait_ms = 10_000

/// What the tool runs for: the tables and settings the server's environment gives, the rows,
/// and the loop over the real socket.
fn run() -> Result(Int, Refused) {
  use mode <- result.try(parse(arguments: argv.load().arguments))
  // Cheap check first: a key no row has refuses before any table, database or socket.
  use table_rows <- result.try(
    row_account.list_rows(folder: table_folder.path())
    |> result.map_error(fn(failure) { Refused(row_account.describe(failure)) }),
  )
  use rows <- result.try(rows_for(rows: table_rows, keys: mode.keys))
  runtime.show_info_lines()
  let #(tables, _count) = genesis_prime.load_tables()
  let spawns = genesis_prime.load_content(tables:)
  let settings = genesis_prime.settings(tables:, spawns:)
  let fight_rows = row_data.rows(tables:, settings:)
  // The walk of a creature's path reads its spline, which `load_tables` leaves out.
  use walked <- result.try(
    store.read_more(over: tables, from: table_folder.path(), entries: [
      spline2.entry(),
      spline2_node.entry(),
    ])
    |> result.map_error(fn(error) { Refused(store.describe(error)) }),
  )
  let live =
    Live(
      poll: game_client.poll,
      sleep: process.sleep,
      now: runtime.monotonic_ms,
      silence_wait_ms:,
    )
  play_rows(
    rows:,
    shell: Shell(
      setup: fn(row) { row_data.setup(tables: walked, settings:, row:) },
      run_row: fn(row, setup) {
        row_run.run(
          row:,
          stood_in: fn(quest_id) {
            quest_plan.stood_in(sources: setup.sources, quest_id:)
          },
          limit_ms: mode.limit_ms,
          dir: mode.dir,
          work: work(
            row:,
            setup:,
            fight_rows:,
            enter: fn() { enter(row:, ports: mode.ports) },
            live:,
          ),
          hooks: row_run.real(),
        )
      },
      say: io.println,
    ),
  )
}

pub fn main() -> Nil {
  case run() {
    Ok(status) -> dev_exit.halt(status)
    Error(refused) ->
      dev_database.finish(result: Error(refused), describe: fn(refused) {
        refused.words
      })
  }
}
